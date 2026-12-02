import asyncio
import os
import unittest
import uuid
from types import SimpleNamespace
from fastapi import HTTPException
from unittest.mock import patch

os.environ.setdefault("DATABASE_URL", "sqlite://")

from backend.app import main


class CollaborationEndpointTests(unittest.TestCase):
    def setUp(self):
        self.db = main.SessionLocal()
        main.manager.sessions.clear()
        main.manager.connections.clear()
        self.suffix = uuid.uuid4().hex

    def tearDown(self):
        self.db.close()

    def test_group_messages_are_visible_to_each_recipient_and_deletable(self):
        sender = f"sender-{self.suffix}@example.com"
        recipient_a = f"a-{self.suffix}@example.com"
        recipient_b = f"b-{self.suffix}@example.com"
        message = main.ChatHistory(
            session_id="1234",
            sender_email=sender,
            receiver_email=recipient_a,
            message_text="Hello group",
            timestamp="2026-01-01T00:00:00",
        )
        self.db.add(message)
        self.db.flush()
        self.db.add_all([
            main.ChatRecipient(message_id=message.id, recipient_email=recipient_a),
            main.ChatRecipient(message_id=message.id, recipient_email=recipient_b),
        ])
        self.db.commit()

        for email in (recipient_a, recipient_b):
            user = main.User(email=email)
            self.assertEqual(main.get_history(user, self.db)[0]["text"], "Hello group")

        main.delete_single_message(message.id, main.User(email=recipient_b), self.db)
        self.assertEqual(main.get_history(main.User(email=recipient_a), self.db), [])

    def test_invite_creates_notification_and_session_for_contact(self):
        inviter = f"inviter-{self.suffix}@example.com"
        recipient = f"recipient-{self.suffix}@example.com"
        self.db.add(main.Contact(
            owner_email=inviter,
            contact_name="Recipient",
            contact_email=recipient,
        ))
        self.db.commit()

        result = main.invite_contact(recipient, main.User(email=inviter, name="Inviter"), self.db)

        self.assertIn(result["session_id"], main.manager.sessions)
        notification = main.get_notifications(main.User(email=recipient), self.db)[0]
        self.assertEqual(notification["session_id"], result["session_id"])
        self.assertEqual(notification["from"], inviter)
        self.assertEqual(notification["status"], "pending")

    def test_unanswered_invitation_becomes_missed_after_sixty_seconds(self):
        sender = f"caller-{self.suffix}@example.com"
        recipient = f"callee-{self.suffix}@example.com"
        notification = main.Notification(
            recipient_email=recipient,
            sender_email=sender,
            session_id="1234",
            created_at=(main.datetime.utcnow() - main.timedelta(seconds=61)).isoformat(),
        )
        self.db.add(notification)
        self.db.commit()

        result = main.get_notifications(main.User(email=recipient), self.db)[0]

        self.assertEqual(result["status"], "missed")
        self.assertTrue(result["is_read"])

    def test_declining_invitation_records_declined_status(self):
        sender = f"caller-{self.suffix}@example.com"
        recipient = f"callee-{self.suffix}@example.com"
        notification = main.Notification(
            recipient_email=recipient,
            sender_email=sender,
            session_id="1234",
            created_at=main.datetime.utcnow().isoformat(),
        )
        self.db.add(notification)
        self.db.commit()

        result = main.decline_notification(
            notification.id,
            main.User(email=recipient),
            self.db,
        )

        self.assertEqual(result["status"], "declined")
        caller_notification = main.get_notifications(main.User(email=sender), self.db)[0]
        self.assertEqual(caller_notification["status"], "declined")

    def test_joining_an_invitation_records_accepted_status(self):
        sender = f"caller-{self.suffix}@example.com"
        recipient = f"callee-{self.suffix}@example.com"
        main.manager.create_session("4321", sender)
        notification = main.Notification(
            recipient_email=recipient,
            sender_email=sender,
            session_id="4321",
            created_at=main.datetime.utcnow().isoformat(),
        )
        self.db.add(notification)
        self.db.commit()

        result = asyncio.run(main.join_session(
            main.SessionJoin(
                session_id="4321",
                user_id=recipient,
                notification_id=notification.id,
            ),
            self.db,
        ))

        self.assertEqual(result["status"], "joined")
        self.assertEqual(notification.status, "accepted")

    def test_profile_update_refreshes_contacts_from_shared_profile(self):
        owner_email = f"owner-{self.suffix}@example.com"
        viewer_email = f"viewer-{self.suffix}@example.com"
        owner = main.User(
            name=f"Old Name {self.suffix}",
            email=owner_email,
            hashed_password="unused",
            is_verified=True,
        )
        viewer = main.User(
            name=f"Viewer {self.suffix}",
            email=viewer_email,
            hashed_password="unused",
            is_verified=True,
        )
        self.db.add_all([owner, viewer])
        self.db.flush()
        self.db.add(main.Contact(
            owner_email=viewer_email,
            contact_name=owner.name,
            contact_email=owner_email,
        ))
        self.db.commit()

        asyncio.run(main.update_profile(
            main.UserProfileUpdate(
                name=f"New Name {self.suffix}",
                profile_pic="data:image/jpeg;base64,dGVzdA==",
            ),
            owner,
            self.db,
        ))

        self.assertEqual(main.get_contacts(viewer, self.db)[0]["name"], f"New Name {self.suffix}")
        self.assertEqual(
            main.get_contacts(viewer, self.db)[0]["profile_pic"],
            "data:image/jpeg;base64,dGVzdA==",
        )

    def test_group_invite_sends_one_session_code_to_all_selected_contacts(self):
        inviter_email = f"group-host-{self.suffix}@example.com"
        invitee_emails = [
            f"group-a-{self.suffix}@example.com",
            f"group-b-{self.suffix}@example.com",
        ]
        inviter = main.User(
            name=f"Group Host {self.suffix}",
            email=inviter_email,
            hashed_password="unused",
            is_verified=True,
        )
        invitees = [
            main.User(
                name=f"Group Guest {index} {self.suffix}",
                email=email,
                hashed_password="unused",
                is_verified=True,
            )
            for index, email in enumerate(invitee_emails)
        ]
        self.db.add_all([inviter, *invitees])
        self.db.flush()
        self.db.add_all([
            main.Contact(
                owner_email=inviter_email,
                contact_name=invitee.name,
                contact_email=invitee.email,
            )
            for invitee in invitees
        ])
        self.db.commit()

        result = main.invite_group(
            main.GroupSessionInvite(contact_emails=invitee_emails),
            inviter,
            self.db,
        )

        self.assertEqual(main.manager.sessions[result["session_id"]]["users"], {inviter_email})
        notifications = [
            main.get_notifications(main.User(email=email), self.db)[0]
            for email in invitee_emails
        ]
        self.assertEqual(
            {notification["session_id"] for notification in notifications},
            {result["session_id"]},
        )
        self.assertEqual(len(result["invitees"]), 2)

    def test_history_includes_profiles_for_each_group_participant(self):
        sender_email = f"history-sender-{self.suffix}@example.com"
        recipient_email = f"history-recipient-{self.suffix}@example.com"
        second_recipient_email = f"history-second-recipient-{self.suffix}@example.com"
        sender = main.User(
            name=f"Sender {self.suffix}",
            email=sender_email,
            hashed_password="unused",
            profile_pic="https://example.com/sender.png",
        )
        recipient = main.User(
            name=f"Recipient {self.suffix}",
            email=recipient_email,
            hashed_password="unused",
            profile_pic="https://example.com/recipient.png",
        )
        second_recipient = main.User(
            name=f"Second Recipient {self.suffix}",
            email=second_recipient_email,
            hashed_password="unused",
            profile_pic="https://example.com/second-recipient.png",
        )
        message = main.ChatHistory(
            session_id="1234",
            sender_email=sender_email,
            receiver_email=recipient_email,
            message_text="Hello",
            timestamp="2026-01-01T00:00:00",
        )
        self.db.add_all([sender, recipient, second_recipient, message])
        self.db.flush()
        self.db.add_all([
            main.ChatRecipient(message_id=message.id, recipient_email=recipient_email),
            main.ChatRecipient(message_id=message.id, recipient_email=second_recipient_email),
        ])
        self.db.commit()

        result = main.get_history(recipient, self.db)[0]

        self.assertEqual(set(result["recipients"]), {recipient_email, second_recipient_email})
        profiles = {person["email"]: person for person in result["participants"]}
        self.assertEqual(profiles[sender_email]["name"], f"Sender {self.suffix}")
        self.assertEqual(profiles[sender_email]["profile_pic"], "https://example.com/sender.png")
        self.assertEqual(profiles[recipient_email]["profile_pic"], "https://example.com/recipient.png")
        self.assertEqual(
            profiles[second_recipient_email]["profile_pic"],
            "https://example.com/second-recipient.png",
        )

    def test_login_accepts_case_insensitive_name_and_legacy_email(self):
        user = main.User(
            name=f"Login Name {self.suffix}",
            email=f"login-{self.suffix}@example.com",
            hashed_password="stored-password-hash",
            is_verified=True,
        )
        self.db.add(user)
        self.db.commit()

        with patch.object(main.pwd_context, "verify", return_value=True):
            for identifier in (user.name.upper(), user.email):
                with self.subTest(identifier=identifier):
                    result = main.login(
                        SimpleNamespace(username=identifier, password="CorrectPassword123"),
                        self.db,
                    )
                    self.assertEqual(result["email"], user.email)

        with patch.object(main.pwd_context, "verify", return_value=False):
            with self.assertRaises(HTTPException) as error:
                main.login(
                    SimpleNamespace(username=user.name, password="wrong-password"),
                    self.db,
                )
        self.assertEqual(error.exception.status_code, 401)

    def test_verified_deletion_frees_email_and_removes_account_data(self):
        email = f"delete-{self.suffix}@example.com"
        other_email = f"other-{self.suffix}@example.com"
        user = main.User(
            name=f"Delete Me {self.suffix}",
            email=email,
            hashed_password="stored-password-hash",
            is_verified=True,
        )
        self.db.add(user)
        self.db.flush()
        self.db.add_all([
            main.Contact(owner_email=email, contact_name="Other", contact_email=other_email),
            main.Contact(owner_email=other_email, contact_name=user.name, contact_email=email),
            main.Notification(
                recipient_email=email,
                sender_email=other_email,
                session_id="1234",
                created_at="2026-01-01T00:00:00",
            ),
        ])

        outgoing = main.ChatHistory(
            session_id="1234",
            sender_email=email,
            receiver_email=other_email,
            message_text="Outgoing",
            timestamp="2026-01-01T00:00:00",
        )
        incoming_direct = main.ChatHistory(
            session_id="1234",
            sender_email=other_email,
            receiver_email=email,
            message_text="Direct incoming",
            timestamp="2026-01-01T00:00:01",
        )
        incoming_group = main.ChatHistory(
            session_id="1234",
            sender_email=other_email,
            receiver_email=email,
            message_text="Group incoming",
            timestamp="2026-01-01T00:00:02",
        )
        self.db.add_all([outgoing, incoming_direct, incoming_group])
        self.db.flush()
        outgoing_id = outgoing.id
        incoming_direct_id = incoming_direct.id
        incoming_group_id = incoming_group.id
        self.db.add_all([
            main.ChatRecipient(message_id=outgoing_id, recipient_email=other_email),
            main.ChatRecipient(message_id=incoming_direct_id, recipient_email=email),
            main.ChatRecipient(message_id=incoming_group_id, recipient_email=email),
            main.ChatRecipient(message_id=incoming_group_id, recipient_email=other_email),
        ])
        self.db.commit()

        with patch.dict(os.environ, {"BREVO_API_KEY": "test"}), patch.object(
            main, "send_otp_email", return_value=True
        ) as send_email:
            main.request_account_deletion(main.ForgotPasswordRequest(email=email), self.db)
            send_email.assert_called_once()

        challenge = self.db.query(main.AccountDeletionChallenge).filter_by(email=email).one()
        asyncio.run(main.confirm_account_deletion(
            main.AccountDeletionConfirm(email=email, otp=challenge.otp),
            self.db,
        ))

        self.assertIsNone(self.db.query(main.User).filter_by(email=email).first())
        self.assertEqual(self.db.query(main.Contact).filter(
            (main.Contact.owner_email == email) | (main.Contact.contact_email == email)
        ).count(), 0)
        self.assertEqual(self.db.query(main.Notification).filter(
            (main.Notification.recipient_email == email) | (main.Notification.sender_email == email)
        ).count(), 0)
        self.assertIsNone(self.db.query(main.ChatHistory).filter_by(id=outgoing_id).first())
        self.assertIsNone(self.db.query(main.ChatHistory).filter_by(id=incoming_direct_id).first())
        self.assertIsNotNone(self.db.query(main.ChatHistory).filter_by(id=incoming_group_id).first())
        self.assertEqual(self.db.query(main.ChatRecipient).filter_by(
            message_id=incoming_group_id,
            recipient_email=email,
        ).count(), 0)
        self.assertEqual(self.db.query(main.ChatRecipient).filter_by(
            message_id=incoming_group_id,
            recipient_email=other_email,
        ).count(), 1)

        self.db.add(main.User(
            name=f"Fresh Account {self.suffix}",
            email=email,
            hashed_password="new-password-hash",
            is_verified=False,
        ))
        self.db.commit()

    def test_invalid_deletion_code_does_not_delete_account(self):
        email = f"keep-{self.suffix}@example.com"
        user = main.User(
            name=f"Keep Me {self.suffix}",
            email=email,
            hashed_password="stored-password-hash",
            is_verified=True,
        )
        self.db.add(user)
        self.db.add(main.AccountDeletionChallenge(
            email=email,
            otp="123456",
            created_at=main.datetime.utcnow().isoformat(),
            expires_at=(main.datetime.utcnow() + main.timedelta(minutes=10)).isoformat(),
            attempts=0,
        ))
        self.db.commit()

        with self.assertRaises(HTTPException) as error:
            asyncio.run(main.confirm_account_deletion(
                main.AccountDeletionConfirm(email=email, otp="654321"),
                self.db,
            ))

        self.assertEqual(error.exception.status_code, 400)
        self.assertIsNotNone(self.db.query(main.User).filter_by(email=email).first())
        self.assertEqual(self.db.query(main.AccountDeletionChallenge).filter_by(email=email).one().attempts, 1)
