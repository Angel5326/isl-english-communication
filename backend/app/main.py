import sys
import os
sys.path.append(os.path.dirname(os.path.abspath(__file__)))

from fastapi import FastAPI, WebSocket, WebSocketDisconnect, File, UploadFile, Depends, HTTPException, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.security import OAuth2PasswordBearer, OAuth2PasswordRequestForm
from pydantic import BaseModel, EmailStr
from sqlalchemy import create_engine, Column, Integer, String, Boolean, ForeignKey, exists, or_, and_, func, inspect, text
from sqlalchemy.orm import declarative_base, sessionmaker, Session
from passlib.context import CryptContext
from jose import JWTError, jwt
from datetime import datetime, timedelta, timezone
import uvicorn, json, random, cv2, numpy as np, mediapipe as mp, torch, torch.nn as nn, tempfile, requests
import logging
from pathlib import Path
from typing import Dict, List, Optional

from nlp.gloss_to_english import GlossToEnglish
from nlp.english_to_gloss import EnglishToGloss
from groq import Groq

# --- DATABASE SETUP ---
SQLALCHEMY_DATABASE_URL = os.environ.get("DATABASE_URL", "sqlite:///./handytalk.db")
engine = create_engine(SQLALCHEMY_DATABASE_URL, connect_args={"check_same_thread": False} if "sqlite" in SQLALCHEMY_DATABASE_URL else {})
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

class User(Base):
    __tablename__ = "users"
    id = Column(Integer, primary_key=True, index=True)
    name = Column(String, unique=True, index=True) # Name is now unique for login
    email = Column(String, unique=True, index=True)
    hashed_password = Column(String)
    is_verified = Column(Boolean, default=False)
    otp = Column(String, nullable=True)
    profile_pic = Column(String, nullable=True)

class Contact(Base):
    __tablename__ = "contacts"
    id = Column(Integer, primary_key=True, index=True)
    owner_email = Column(String, index=True)
    contact_name = Column(String)
    contact_email = Column(String)

class ChatHistory(Base):
    __tablename__ = "chat_history"
    id = Column(Integer, primary_key=True, index=True)
    session_id = Column(String, index=True)
    sender_email = Column(String, index=True)
    receiver_email = Column(String, index=True)
    message_text = Column(String)
    timestamp = Column(String)

class ChatRecipient(Base):
    __tablename__ = "chat_recipients"
    id = Column(Integer, primary_key=True, index=True)
    message_id = Column(Integer, ForeignKey("chat_history.id"), index=True)
    recipient_email = Column(String, index=True)

class Notification(Base):
    __tablename__ = "notifications"
    id = Column(Integer, primary_key=True, index=True)
    recipient_email = Column(String, index=True)
    sender_email = Column(String, index=True)
    session_id = Column(String, index=True)
    created_at = Column(String)
    is_read = Column(Boolean, default=False)
    status = Column(String, nullable=False, default="pending", server_default="pending")

class AccountDeletionChallenge(Base):
    __tablename__ = "account_deletion_challenges"
    id = Column(Integer, primary_key=True, index=True)
    email = Column(String, unique=True, index=True)
    otp = Column(String)
    created_at = Column(String)
    expires_at = Column(String)
    attempts = Column(Integer, default=0)

Base.metadata.create_all(bind=engine)
if "status" not in {column["name"] for column in inspect(engine).get_columns("notifications")}:
    with engine.begin() as connection:
        connection.execute(text(
            "ALTER TABLE notifications ADD COLUMN status VARCHAR NOT NULL DEFAULT 'pending'"
        ))
        connection.execute(text(
            "UPDATE notifications SET status = 'accepted' WHERE is_read = TRUE"
        ))

def get_db():
    db = SessionLocal()
    try: yield db
    finally: db.close()

# --- AUTH SETUP ---
SECRET_KEY = "handy_talk_super_secret_key"
ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_MINUTES = 60 * 24 * 7

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")
oauth2_scheme = OAuth2PasswordBearer(tokenUrl="api/login")

app = FastAPI(title="ISL-English Real-Time Server")
app.add_middleware(CORSMiddleware, allow_origin_regex=r"http://localhost:\d+|https://.*", allow_credentials=True, allow_methods=["*"], allow_headers=["*"])

# --- PYDANTIC MODELS ---
class UserRegister(BaseModel):
    name: str
    email: EmailStr
    password: str

class OTPVerify(BaseModel):
    email: EmailStr
    otp: str

class ForgotPasswordRequest(BaseModel):
    email: EmailStr

class AccountDeletionConfirm(BaseModel):
    email: EmailStr
    otp: str

class ResetPasswordRequest(BaseModel):
    email: EmailStr
    otp: str
    new_password: str

class UserProfileUpdate(BaseModel):
    name: str
    profile_pic: Optional[str] = None

class ContactAdd(BaseModel):
    contact_name: str
    contact_email: EmailStr

class TranslateRequest(BaseModel):
    gloss: str

class EnglishRequest(BaseModel):
    text: str

class SessionCreate(BaseModel):
    user_id: str
    session_id: Optional[str] = None

class SessionJoin(BaseModel):
    session_id: str
    user_id: str
    notification_id: Optional[int] = None

class GroupSessionInvite(BaseModel):
    contact_emails: List[EmailStr]

class SaveChatRequest(BaseModel):
    session_id: str
    receiver_email: str
    text: str

# --- AUTH UTILS ---
def create_access_token(data: dict):
    to_encode = data.copy()
    expire = datetime.utcnow() + timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES)
    to_encode.update({"exp": expire})
    return jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)

def get_current_user(token: str = Depends(oauth2_scheme), db: Session = Depends(get_db)):
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        email: str = payload.get("sub")
    except JWTError: raise HTTPException(status_code=401, detail="Could not validate credentials")
    user = db.query(User).filter(User.email == email).first()
    if user is None: raise HTTPException(status_code=401, detail="User not found")
    return user

def send_otp_email(receiver_email: str, otp: str, subject: str = "Handy Talk - Verify", log_fallback_otp: bool = True):
    api_key = os.environ.get("BREVO_API_KEY")
    if not api_key:
        print("⚠️ BREVO_API_KEY missing.")
        if log_fallback_otp:
            print(f"Fallback OTP for {receiver_email} is: {otp}")
        return False

    url = "https://api.brevo.com/v3/smtp/email"
    headers = {"accept": "application/json", "api-key": api_key, "content-type": "application/json"}
    payload = {
        "sender": {"name": "Handy Talk", "email": "abiangelin814@gmail.com"},
        "to": [{"email": receiver_email}],
        "subject": subject,
        "htmlContent": f"<html><body><h2>Your OTP is: {otp}</h2></body></html>"
    }
    try:
        response = requests.post(url, json=payload, headers=headers)
        if response.status_code == 201:
            print(f"✅ Email sent to {receiver_email}")
            return True
        else:
            print(f"❌ Brevo error: {response.text}")
            if log_fallback_otp:
                print(f"Fallback OTP for {receiver_email} is: {otp}")
            return False
    except Exception as e:
        print(f"❌ Network error: {e}")
        if log_fallback_otp:
            print(f"Fallback OTP for {receiver_email} is: {otp}")
        return False

# --- AUTH ENDPOINTS ---
@app.post("/api/register")
def register(user: UserRegister, db: Session = Depends(get_db)):
    db_user = db.query(User).filter((User.email == user.email) | (User.name == user.name)).first()
    otp = str(random.randint(100000, 999999))
    
    if db_user:
        if db_user.is_verified:
            raise HTTPException(status_code=400, detail="Email or Name already registered.")
        else:
            db_user.hashed_password = pwd_context.hash(user.password)
            db_user.email = user.email
            db_user.otp = otp
            db.commit()
            send_otp_email(user.email, otp)
            return {"message": "New OTP sent to your email."}

    new_user = User(name=user.name, email=user.email, hashed_password=pwd_context.hash(user.password), otp=otp)
    db.add(new_user)
    db.commit()
    send_otp_email(user.email, otp)
    return {"message": "User registered. Please check email."}

@app.post("/api/verify-otp")
def verify_otp(data: OTPVerify, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.email == data.email).first()
    if not user or user.otp != data.otp: raise HTTPException(status_code=400, detail="Invalid OTP")
    user.is_verified = True
    user.otp = None
    db.commit()
    return {"message": "Account verified successfully."}

@app.post("/api/login")
def login(form_data: OAuth2PasswordRequestForm = Depends(), db: Session = Depends(get_db)):
    login_identifier = form_data.username.strip()
    user = db.query(User).filter(func.lower(User.name) == login_identifier.lower()).first()
    if user is None:
        user = db.query(User).filter(func.lower(User.email) == login_identifier.lower()).first()
    if not user or not pwd_context.verify(form_data.password, user.hashed_password):
        raise HTTPException(status_code=401, detail="Incorrect name/email or password")
    if not user.is_verified: raise HTTPException(status_code=403, detail="Please verify your email first")
    
    access_token = create_access_token(data={"sub": user.email})
    return {"access_token": access_token, "token_type": "bearer", "name": user.name, "email": user.email, "profile_pic": user.profile_pic}

@app.get("/api/user/profile")
def get_profile(current_user: User = Depends(get_current_user)):
    return {"name": current_user.name, "email": current_user.email, "profile_pic": current_user.profile_pic}

@app.put("/api/user/profile")
async def update_profile(data: UserProfileUpdate, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    name = data.name.strip()
    if not name:
        raise HTTPException(status_code=400, detail="Name cannot be empty")
    existing_user = db.query(User).filter(User.name == name, User.id != current_user.id).first()
    if existing_user:
        raise HTTPException(status_code=409, detail="Name is already in use")
    current_user.name = name
    if data.profile_pic is not None: current_user.profile_pic = data.profile_pic
    db.query(Contact).filter(Contact.contact_email == current_user.email).update(
        {Contact.contact_name: current_user.name}, synchronize_session=False
    )
    db.commit()
    for session_id, connections in list(manager.connections.items()):
        if current_user.email in connections:
            await manager.broadcast(session_id, {
                "type": "profile",
                "user_id": current_user.email,
                "partner_name": current_user.name,
                "partner_pic": current_user.profile_pic,
            }, exclude_user=current_user.email)
    return {"message": "Profile updated"}

@app.post("/api/forgot-password")
def forgot_password(data: ForgotPasswordRequest, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.email == data.email).first()
    if not user: raise HTTPException(status_code=404, detail="Email not found")
    otp = str(random.randint(100000, 999999))
    user.otp = otp
    db.commit()
    send_otp_email(user.email, otp, "Handy Talk - Password Reset")
    return {"message": "OTP sent to email."}

@app.post("/api/reset-password")
def reset_password(data: ResetPasswordRequest, db: Session = Depends(get_db)):
    user = db.query(User).filter(User.email == data.email).first()
    if not user or user.otp != data.otp: raise HTTPException(status_code=400, detail="Invalid OTP")
    user.hashed_password = pwd_context.hash(data.new_password)
    user.otp = None
    db.commit()
    return {"message": "Password reset successfully."}

@app.post("/api/account/delete/request")
def request_account_deletion(data: ForgotPasswordRequest, db: Session = Depends(get_db)):
    if not os.environ.get("BREVO_API_KEY"):
        raise HTTPException(status_code=503, detail="Email verification is not configured.")

    email = str(data.email)
    user = db.query(User).filter(User.email == email).first()
    if user is None:
        return {"message": "If an account exists for this email, a verification code was sent."}

    now = datetime.utcnow()
    challenge = db.query(AccountDeletionChallenge).filter(
        AccountDeletionChallenge.email == email
    ).first()
    if challenge:
        created_at = datetime.fromisoformat(challenge.created_at)
        if now - created_at < timedelta(seconds=60):
            return {"message": "If an account exists for this email, a verification code was sent."}
        challenge.otp = str(random.randint(100000, 999999))
        challenge.created_at = now.isoformat()
        challenge.expires_at = (now + timedelta(minutes=10)).isoformat()
        challenge.attempts = 0
    else:
        challenge = AccountDeletionChallenge(
            email=email,
            otp=str(random.randint(100000, 999999)),
            created_at=now.isoformat(),
            expires_at=(now + timedelta(minutes=10)).isoformat(),
            attempts=0,
        )
        db.add(challenge)

    db.commit()
    if not send_otp_email(
        email,
        challenge.otp,
        "Handy Talk - Confirm Account Deletion",
        log_fallback_otp=False,
    ):
        db.delete(challenge)
        db.commit()
        raise HTTPException(status_code=503, detail="Could not send the verification email. Please try again.")
    return {"message": "If an account exists for this email, a verification code was sent."}

@app.post("/api/account/delete/confirm")
async def confirm_account_deletion(data: AccountDeletionConfirm, db: Session = Depends(get_db)):
    email = str(data.email)
    challenge = db.query(AccountDeletionChallenge).filter(
        AccountDeletionChallenge.email == email
    ).first()
    invalid_code = HTTPException(status_code=400, detail="Invalid or expired verification code")
    if challenge is None:
        raise invalid_code
    if datetime.utcnow() >= datetime.fromisoformat(challenge.expires_at):
        db.delete(challenge)
        db.commit()
        raise invalid_code
    if challenge.otp != data.otp:
        challenge.attempts += 1
        if challenge.attempts >= 5:
            db.delete(challenge)
        db.commit()
        raise invalid_code

    user = db.query(User).filter(User.email == email).first()
    if user is None:
        db.delete(challenge)
        db.commit()
        raise invalid_code

    sent_ids = [
        row[0] for row in db.query(ChatHistory.id).filter(ChatHistory.sender_email == email).all()
    ]
    received_ids = [
        row[0] for row in db.query(ChatRecipient.message_id).filter(
            ChatRecipient.recipient_email == email
        ).all()
    ]
    db.query(ChatRecipient).filter(or_(
        ChatRecipient.recipient_email == email,
        ChatRecipient.message_id.in_(sent_ids),
    )).delete(synchronize_session=False)

    message_ids_to_delete = set(sent_ids)
    if received_ids:
        orphaned_received = db.query(ChatHistory.id).filter(
            ChatHistory.id.in_(received_ids),
            ~exists().where(ChatRecipient.message_id == ChatHistory.id),
        ).all()
        message_ids_to_delete.update(row[0] for row in orphaned_received)

    legacy_received = db.query(ChatHistory.id).filter(
        ChatHistory.receiver_email == email,
        ~exists().where(ChatRecipient.message_id == ChatHistory.id),
    ).all()
    message_ids_to_delete.update(row[0] for row in legacy_received)
    if message_ids_to_delete:
        db.query(ChatRecipient).filter(
            ChatRecipient.message_id.in_(message_ids_to_delete)
        ).delete(synchronize_session=False)
        db.query(ChatHistory).filter(
            ChatHistory.id.in_(message_ids_to_delete)
        ).delete(synchronize_session=False)

    db.query(Contact).filter(or_(
        Contact.owner_email == email,
        Contact.contact_email == email,
    )).delete(synchronize_session=False)
    db.query(Notification).filter(or_(
        Notification.recipient_email == email,
        Notification.sender_email == email,
    )).delete(synchronize_session=False)
    deleted_name = user.name
    db.delete(challenge)
    db.delete(user)
    db.commit()

    for session_id in list(manager.sessions):
        session = manager.sessions[session_id]
        session["users"].discard(email)
        connection = manager.connections.get(session_id, {}).pop(email, None)
        if connection is not None:
            try:
                await connection.close(code=1008)
            except RuntimeError as error:
                logging.getLogger(__name__).warning("Could not close deleted user's session socket: %s", error)
        if not session["users"]:
            manager.sessions.pop(session_id, None)
            manager.connections.pop(session_id, None)

    return {"status": "deleted", "name": deleted_name, "email": email}

# --- CONTACTS ENDPOINTS ---
@app.post("/api/contacts/add")
def add_contact(contact: ContactAdd, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    target_user = db.query(User).filter(User.email == contact.contact_email, User.is_verified == True).first()
    if not target_user: raise HTTPException(status_code=404, detail="User not found")
    new_contact = Contact(owner_email=current_user.email, contact_name=target_user.name, contact_email=target_user.email)
    db.add(new_contact)
    db.commit()
    return {"message": "Contact added"}

@app.get("/api/contacts")
def get_contacts(current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    contacts = db.query(Contact).filter(Contact.owner_email == current_user.email).all()
    contact_users = {
        user.email: user
        for user in db.query(User).filter(User.email.in_([c.contact_email for c in contacts])).all()
    }
    return [{
        "name": contact_users[c.contact_email].name if c.contact_email in contact_users else c.contact_name,
        "email": c.contact_email,
        "profile_pic": contact_users[c.contact_email].profile_pic if c.contact_email in contact_users else None,
    } for c in contacts]

@app.delete("/api/contacts/{contact_email}")
def delete_contact(contact_email: str, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    contact = db.query(Contact).filter(Contact.owner_email == current_user.email, Contact.contact_email == contact_email).first()
    if contact:
        db.delete(contact)
        db.commit()
    return {"message": "Deleted"}

# --- CHAT HISTORY ENDPOINTS ---
@app.post("/api/chat/save")
def save_chat(data: SaveChatRequest, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    msg = ChatHistory(session_id=data.session_id, sender_email=current_user.email, receiver_email=data.receiver_email, message_text=data.text, timestamp=datetime.utcnow().isoformat())
    db.add(msg)
    db.commit()
    db.add(ChatRecipient(message_id=msg.id, recipient_email=data.receiver_email))
    db.commit()
    return {"status": "saved"}

@app.get("/api/chat/history")
def get_history(current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    is_recipient = exists().where(
        ChatRecipient.message_id == ChatHistory.id,
        ChatRecipient.recipient_email == current_user.email,
    )
    query = db.query(ChatHistory).filter(or_(
        ChatHistory.sender_email == current_user.email,
        ChatHistory.receiver_email == current_user.email,
        is_recipient,
    ))
    history = query.order_by(ChatHistory.timestamp.desc()).all()
    message_ids = [message.id for message in history]
    recipients_by_message = {}
    if message_ids:
        recipient_rows = db.query(ChatRecipient).filter(ChatRecipient.message_id.in_(message_ids)).all()
        for recipient in recipient_rows:
            recipients_by_message.setdefault(recipient.message_id, []).append(recipient.recipient_email)

    participant_emails = set()
    for message in history:
        participant_emails.add(message.sender_email)
        recipients = recipients_by_message.get(message.id) or [message.receiver_email]
        participant_emails.update(email for email in recipients if email)
    profiles = {
        user.email: {"email": user.email, "name": user.name or user.email, "profile_pic": user.profile_pic}
        for user in db.query(User).filter(User.email.in_(participant_emails)).all()
    } if participant_emails else {}

    result = []
    for message in history:
        recipients = recipients_by_message.get(message.id) or ([message.receiver_email] if message.receiver_email else [])
        participants = list(dict.fromkeys([message.sender_email, *recipients]))
        result.append({
            "id": message.id,
            "session_id": message.session_id,
            "sender": message.sender_email,
            "receiver": message.receiver_email,
            "text": message.message_text,
            "time": message.timestamp,
            "recipients": recipients,
            "participants": [
                profiles.get(email, {"email": email, "name": email, "profile_pic": None})
                for email in participants
            ],
        })
    return result

@app.delete("/api/chat/history/{msg_id}")
def delete_single_message(msg_id: int, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    is_recipient = exists().where(
        ChatRecipient.message_id == ChatHistory.id,
        ChatRecipient.recipient_email == current_user.email,
    )
    msg = db.query(ChatHistory).filter(
        ChatHistory.id == msg_id,
        or_(ChatHistory.sender_email == current_user.email, ChatHistory.receiver_email == current_user.email, is_recipient),
    ).first()
    if msg:
        db.query(ChatRecipient).filter(ChatRecipient.message_id == msg.id).delete(synchronize_session=False)
        db.delete(msg)
        db.commit()
    return {"status": "deleted"}

@app.delete("/api/chat/history/clear/all")
def clear_all_history(current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    is_recipient = exists().where(
        ChatRecipient.message_id == ChatHistory.id,
        ChatRecipient.recipient_email == current_user.email,
    )
    messages = db.query(ChatHistory).filter(or_(
        ChatHistory.sender_email == current_user.email,
        ChatHistory.receiver_email == current_user.email,
        is_recipient,
    )).all()
    message_ids = [message.id for message in messages]
    if message_ids:
        db.query(ChatRecipient).filter(ChatRecipient.message_id.in_(message_ids)).delete(synchronize_session=False)
        db.query(ChatHistory).filter(ChatHistory.id.in_(message_ids)).delete(synchronize_session=False)
    db.commit()
    return {"status": "cleared"}

# --- CALL INVITATIONS ---
@app.post("/api/session/invite")
def invite_contact(contact_email: EmailStr, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    contact = db.query(Contact).filter(
        Contact.owner_email == current_user.email,
        Contact.contact_email == str(contact_email),
    ).first()
    if not contact:
        raise HTTPException(status_code=404, detail="Contact not found")

    session_id = None
    for _ in range(20):
        candidate = str(random.randint(1000, 9999))
        if candidate not in manager.sessions:
            session_id = candidate
            break
    if session_id is None:
        raise HTTPException(status_code=503, detail="Could not allocate a session code")

    manager.create_session(session_id, current_user.email)
    notification = Notification(
        recipient_email=str(contact_email),
        sender_email=current_user.email,
        session_id=session_id,
        created_at=datetime.utcnow().isoformat(),
    )
    db.add(notification)
    db.commit()
    return {"session_id": session_id, "recipient_name": contact.contact_name}

@app.post("/api/session/group-invite")
def invite_group(data: GroupSessionInvite, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    invitee_emails = list(dict.fromkeys(str(email) for email in data.contact_emails))
    if len(invitee_emails) < 2:
        raise HTTPException(status_code=400, detail="Select at least two contacts for a group session")
    if current_user.email in invitee_emails:
        raise HTTPException(status_code=400, detail="You cannot invite yourself")

    contacts = db.query(Contact).filter(
        Contact.owner_email == current_user.email,
        Contact.contact_email.in_(invitee_emails),
    ).all()
    if {contact.contact_email for contact in contacts} != set(invitee_emails):
        raise HTTPException(status_code=404, detail="One or more selected contacts were not found")

    users = db.query(User).filter(
        User.email.in_(invitee_emails),
        User.is_verified == True,
    ).all()
    if {user.email for user in users} != set(invitee_emails):
        raise HTTPException(status_code=404, detail="One or more selected contacts are unavailable")

    session_id = next(
        (candidate for candidate in (str(random.randint(1000, 9999)) for _ in range(20)) if candidate not in manager.sessions),
        None,
    )
    if session_id is None:
        raise HTTPException(status_code=503, detail="Could not allocate a session code")

    manager.create_session(session_id, current_user.email)
    now = datetime.utcnow().isoformat()
    db.add_all([
        Notification(
            recipient_email=email,
            sender_email=current_user.email,
            session_id=session_id,
            created_at=now,
        )
        for email in invitee_emails
    ])
    db.commit()
    return {
        "session_id": session_id,
        "invitees": [{"email": user.email, "name": user.name} for user in users],
    }

@app.get("/api/notifications")
def get_notifications(current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    _expire_pending_call_notifications(db, current_user.email)
    notifications = db.query(Notification).filter(
        or_(
            Notification.recipient_email == current_user.email,
            and_(
                Notification.sender_email == current_user.email,
                Notification.status != "pending",
            ),
        )
    ).order_by(Notification.created_at.desc()).all()
    result = []
    for item in notifications:
        direction = "incoming" if item.recipient_email == current_user.email else "outgoing"
        contact_email = item.sender_email if direction == "incoming" else item.recipient_email
        contact_name = db.query(User.name).filter(User.email == contact_email).scalar() or contact_email
        result.append({
            "id": item.id,
            "from": db.query(User.name).filter(User.email == item.sender_email).scalar() or item.sender_email,
            "contact": contact_name,
            "direction": direction,
            "session_id": item.session_id,
            "time": item.created_at,
            "is_read": item.is_read,
            "status": item.status,
        })
    return result

def _expire_pending_call_notifications(db: Session, user_email: str):
    pending = db.query(Notification).filter(
        Notification.status == "pending",
        or_(
            Notification.recipient_email == user_email,
            Notification.sender_email == user_email,
        ),
    ).all()
    now = datetime.now(timezone.utc)
    changed = False
    for item in pending:
        try:
            created_at = datetime.fromisoformat(item.created_at)
        except (TypeError, ValueError):
            logging.getLogger(__name__).warning(
                "Invalid call notification timestamp for notification %s",
                item.id,
            )
            continue
        if created_at.tzinfo is None:
            created_at = created_at.replace(tzinfo=timezone.utc)
        if created_at <= now - timedelta(seconds=60):
            item.status = "missed"
            item.is_read = True
            changed = True
    if changed:
        db.commit()

@app.post("/api/notifications/{notification_id}/decline")
def decline_notification(
    notification_id: int,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    _expire_pending_call_notifications(db, current_user.email)
    notification = db.query(Notification).filter(
        Notification.id == notification_id,
        Notification.recipient_email == current_user.email,
    ).first()
    if not notification:
        raise HTTPException(status_code=404, detail="Call invitation not found")
    if notification.status != "pending":
        raise HTTPException(status_code=409, detail="This call invitation is no longer pending")

    notification.status = "declined"
    notification.is_read = True
    db.commit()
    return {"status": notification.status}

@app.post("/api/notifications/{notification_id}/read")
def mark_notification_read(notification_id: int, current_user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    notification = db.query(Notification).filter(
        Notification.id == notification_id,
        Notification.recipient_email == current_user.email,
    ).first()
    if notification:
        notification.is_read = True
        db.commit()
    return {"status": "updated"}

# --- SESSION & WEBSOCKET ---
class SessionManager:
    def __init__(self):
        self.sessions: Dict[str, Dict] = {}
        self.connections: Dict[str, Dict[str, WebSocket]] = {}
    def session_exists(self, session_id: str) -> bool:
        return session_id in self.sessions
    def create_session(self, session_id: str, user_id: str):
        self.sessions[session_id] = {"users": {user_id}}
        self.connections[session_id] = {}
    def add_user(self, session_id: str, user_id: str):
        if session_id in self.sessions: self.sessions[session_id]["users"].add(user_id)
    def add_connection(self, session_id: str, user_id: str, ws: WebSocket):
        if session_id not in self.connections: self.connections[session_id] = {}
        self.connections[session_id][user_id] = ws
    def remove_connection(self, session_id: str, user_id: str):
        if session_id in self.connections: self.connections[session_id].pop(user_id, None)
    async def broadcast(self, session_id: str, message: dict, exclude_user: str = None):
        if session_id in self.connections:
            for uid, ws in list(self.connections[session_id].items()):
                if uid != exclude_user:
                    try: await ws.send_text(json.dumps(message))
                    except Exception: pass

manager = SessionManager()

@app.post("/api/session/create")
async def create_session(data: SessionCreate):
    if data.session_id:
        session_id = data.session_id
        if not session_id.isdigit() or len(session_id) != 4:
            raise HTTPException(status_code=400, detail="Session code must be four digits")
        if session_id in manager.sessions: raise HTTPException(status_code=400, detail="Code in use")
    else:
        session_id = next(
            (candidate for candidate in (str(random.randint(1000, 9999)) for _ in range(20)) if candidate not in manager.sessions),
            None,
        )
        if session_id is None:
            raise HTTPException(status_code=503, detail="Could not allocate a session code")
    manager.create_session(session_id, data.user_id)
    return {"session_id": session_id}

@app.post("/api/session/join")
async def join_session(data: SessionJoin, db: Session = Depends(get_db)):
    if not data.session_id.isdigit() or len(data.session_id) != 4:
        raise HTTPException(status_code=400, detail="Session code must be four digits")
    if data.session_id not in manager.sessions:
        raise HTTPException(status_code=404, detail="Session not found")

    invitation = None
    if data.notification_id is not None:
        _expire_pending_call_notifications(db, data.user_id)
        invitation = db.query(Notification).filter(
            Notification.id == data.notification_id,
            Notification.recipient_email == data.user_id,
            Notification.session_id == data.session_id,
        ).first()
        if not invitation:
            raise HTTPException(status_code=404, detail="Call invitation not found")
        if invitation.status != "pending":
            raise HTTPException(status_code=410, detail="This call invitation has expired")

    manager.add_user(data.session_id, data.user_id)
    invitations = db.query(Notification).filter(
        Notification.recipient_email == data.user_id,
        Notification.session_id == data.session_id,
        Notification.status == "pending",
    ).all()
    for item in invitations:
        item.status = "accepted"
        item.is_read = True
    if invitations:
        db.commit()
    return {"status": "joined"}

@app.get("/api/session/{session_id}/status")
async def session_status(session_id: str):
    if session_id not in manager.sessions: raise HTTPException(status_code=404, detail="Session not found")
    return {"user_count": len(manager.connections.get(session_id, {})), "users": list(manager.sessions[session_id]["users"])}

# --- AI / ML PIPELINE ---
gloss_to_english = GlossToEnglish()
groq_api_key = os.environ.get("GROQ_API_KEY")
groq_client = Groq(api_key=groq_api_key) if groq_api_key else None
english_to_gloss = EnglishToGloss()
mp_hands = mp.solutions.hands
hands_detector = mp_hands.Hands(static_image_mode=False, max_num_hands=2, model_complexity=0, min_detection_confidence=0.5, min_tracking_confidence=0.5)

SEQ_MODEL_PATH = Path("ml/models/sequence_classifier_normalized.pt")
SEQ_LABELS_PATH = Path("ml/models/sequence_labels_normalized.json")
SEQ_LEN = 30
FEATURE_DIM = 126
HIDDEN_DIM = 64

class SignLSTM(nn.Module):
    def __init__(self, input_dim, hidden_dim, num_layers, num_classes):
        super().__init__()
        self.lstm = nn.LSTM(input_dim, hidden_dim, num_layers, batch_first=True)
        self.dropout = nn.Dropout(0.3)
        self.fc = nn.Linear(hidden_dim, num_classes)
    def forward(self, x):
        lstm_out, _ = self.lstm(x)
        return self.fc(self.dropout(lstm_out[:, -1, :]))

sequence_model = None
sequence_labels = None
if SEQ_MODEL_PATH.exists() and SEQ_LABELS_PATH.exists():
    with open(SEQ_LABELS_PATH) as f: sequence_labels = json.load(f)
    sequence_model = SignLSTM(FEATURE_DIM, HIDDEN_DIM, 1, len(sequence_labels))
    sequence_model.load_state_dict(torch.load(SEQ_MODEL_PATH, map_location="cpu"))
    sequence_model.eval()

def normalize_frame(frame_features: np.ndarray) -> np.ndarray:
    left = frame_features[:63].reshape(21, 3)
    right = frame_features[63:].reshape(21, 3)
    def normalize_hand(hand: np.ndarray) -> np.ndarray:
        if np.all(hand == 0): return hand.flatten()
        wrist = hand[0].copy()
        centered = hand - wrist
        ref_dist = np.linalg.norm(centered[9])
        if ref_dist < 1e-6: ref_dist = 1.0
        return (centered / ref_dist).flatten()
    return np.concatenate([normalize_hand(left), normalize_hand(right)])

def extract_landmarks_from_video(video_path: str) -> np.ndarray:
    cap = cv2.VideoCapture(video_path)
    frame_count, sequence = 0, []
    while True:
        ret, frame = cap.read()
        if not ret: break
        frame_count += 1
        if frame_count % 3 != 0: continue
        rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
        results = hands_detector.process(rgb)
        left, right = [0.0] * 63, [0.0] * 63
        if results.multi_hand_landmarks and results.multi_handedness:
            for hand_landmarks, handedness in zip(results.multi_hand_landmarks, results.multi_handedness):
                coords = []
                for lm in hand_landmarks.landmark: coords.extend([lm.x, lm.y, lm.z])
                if handedness.classification[0].label == "Left": left = coords
                else: right = coords
        sequence.append(normalize_frame(np.array(left + right, dtype=np.float32)))
        if len(sequence) >= 30: break
    cap.release()
    return np.array(sequence, dtype=np.float32)

def resample_sequence(seq: np.ndarray, target_len: int = SEQ_LEN) -> np.ndarray:
    n = seq.shape[0]
    if n == 0: return np.zeros((target_len, FEATURE_DIM), dtype=np.float32)
    if n == target_len: return seq
    indices = np.linspace(0, n - 1, target_len).astype(int)
    return seq[indices]

@app.post("/api/predict-sign")
async def predict_sign(video: UploadFile = File(...)):
    if sequence_model is None: return {"gloss": "No model", "confidence": 0.0}
    contents = await video.read()
    if len(contents) < 2000: return {"gloss": "Video too small", "confidence": 0.0}
    with tempfile.NamedTemporaryFile(suffix=".mp4", delete=False) as tmp:
        tmp.write(contents)
        tmp_path = tmp.name
    try: raw_seq = extract_landmarks_from_video(tmp_path)
    finally: os.remove(tmp_path)
    
    if raw_seq.shape[0] == 0: return {"gloss": "No sign", "confidence": 0.0}
    non_zero = np.any(raw_seq != 0, axis=1).sum()
    if non_zero / raw_seq.shape[0] < 0.2: return {"gloss": "No hand", "confidence": 0.0}
    motion_variance = np.var(raw_seq, axis=0).mean()
    if motion_variance < 0.0001: return {"gloss": "No motion", "confidence": 0.0, "reason": "static_hand"}
    
    seq = resample_sequence(raw_seq, SEQ_LEN)
    tensor = torch.tensor(seq, dtype=torch.float32).unsqueeze(0)
    with torch.no_grad():
        probs = torch.softmax(sequence_model(tensor), dim=1)[0]
        pred_idx = int(torch.argmax(probs))
        confidence = float(probs[pred_idx])
    if confidence < 0.50: return {"gloss": "Low confidence", "confidence": round(confidence, 2)}
    return {"gloss": sequence_labels[pred_idx].upper(), "confidence": round(confidence, 2)}

@app.post("/api/translate-gloss")
async def translate_gloss(request: TranslateRequest):
    gloss_text = request.gloss.strip().upper()
    if not gloss_text: return {"english": ""}
    if " " not in gloss_text: return {"english": gloss_text.capitalize()}
    if groq_client is None:
        return {"english": gloss_to_english.translate(request.gloss)}
    try:
        chat = groq_client.chat.completions.create(
            messages=[{"role": "system", "content": "Convert ISL Gloss to grammatically correct English."}, {"role": "user", "content": gloss_text}],
            model="llama3-8b-8192", temperature=0.3,
        )
        return {"english": chat.choices[0].message.content.strip()}
    except Exception:
        return {"english": gloss_to_english.translate(request.gloss)}

@app.post("/api/english-to-isl")
async def english_to_isl(request: EnglishRequest):
    gloss = english_to_gloss.translate(request.text)
    return {"gloss": gloss, "videos": [f"{w}.mp4" for w in gloss.split()]}

@app.websocket("/ws/{session_id}/{user_id}")
async def websocket_endpoint(websocket: WebSocket, session_id: str, user_id: str, db: Session = Depends(get_db)):
    if session_id not in manager.sessions or user_id not in manager.sessions[session_id]["users"]:
        await websocket.close(code=1008)
        return
    await websocket.accept()
    user = db.query(User).filter(User.email == user_id).first()
    partner_pic = user.profile_pic if user else None
    partner_name = user.name if user else user_id
    
    manager.add_connection(session_id, user_id, websocket)
    
    await manager.broadcast(session_id, {
        "type": "system", "text": f"{partner_name} joined.", "user_id": user_id,
        "partner_name": partner_name, "partner_pic": partner_pic,
    }, exclude_user=user_id)
    
    try:
        while True:
            data = await websocket.receive_text()
            message = json.loads(data)
            message["sender"] = user_id
            message["sender_name"] = partner_name
            message["type"] = "chat"
            if message.get("kind") in {"sign", "speak"}:
                recipients = sorted(manager.sessions[session_id]["users"] - {user_id})
                record = ChatHistory(
                    session_id=session_id,
                    sender_email=user_id,
                    receiver_email=recipients[0] if recipients else "",
                    message_text=str(message.get("english") or message.get("text") or message.get("gloss") or ""),
                    timestamp=str(message.get("timestamp") or datetime.utcnow().isoformat()),
                )
                db.add(record)
                db.flush()
                for recipient_email in recipients:
                    db.add(ChatRecipient(message_id=record.id, recipient_email=recipient_email))
                db.commit()
            await manager.broadcast(session_id, message, exclude_user=user_id)
    except WebSocketDisconnect:
        manager.remove_connection(session_id, user_id)
        await manager.broadcast(session_id, {"type": "system", "text": f"{partner_name} left."}, exclude_user=user_id)

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8000)