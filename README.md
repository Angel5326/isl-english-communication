# 🤟 Handy Talk

### A cloud-native, bidirectional Indian Sign Language communication platform

<div align="center">

![Handy Talk](https://img.shields.io/badge/Handy%20Talk-ISL%20Communication-6366F1?style=for-the-badge)
![Platform](https://img.shields.io/badge/Platform-Web%20%26%20Mobile-0EA5E9?style=for-the-badge)
![Status](https://img.shields.io/badge/Status-Active-10B981?style=for-the-badge)

[![Flutter](https://img.shields.io/badge/Flutter-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white)](https://dart.dev/)
[![FastAPI](https://img.shields.io/badge/FastAPI-009688?style=flat-square&logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com/)
[![PyTorch](https://img.shields.io/badge/PyTorch-EE4C2C?style=flat-square&logo=pytorch&logoColor=white)](https://pytorch.org/)
[![MediaPipe](https://img.shields.io/badge/MediaPipe-4285F4?style=flat-square&logo=google&logoColor=white)](https://ai.google.dev/edge/mediapipe)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-316192?style=flat-square&logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![Docker](https://img.shields.io/badge/Docker-2496ED?style=flat-square&logo=docker&logoColor=white)](https://www.docker.com/)
[![Render](https://img.shields.io/badge/Render-46E3B7?style=flat-square&logo=render&logoColor=white)](https://render.com/)

</div>

<p align="center">
  <strong>Not just translation. A real-time conversation bridge between the sign and spoken worlds.</strong>
</p>

---

## 🌍 Why Handy Talk?

Communication barriers remain a major challenge for Deaf and Hard-of-Hearing people. Handy Talk is designed to make everyday conversations more accessible by transforming:

```text
Indian Sign Language  ⇄  Natural English  ⇄  ISL Video
```

The system combines computer vision, temporal deep learning, natural-language processing, WebSockets, and cloud deployment in a single accessible experience. Users on different networks can join a four-digit session and communicate without installing a local backend.

> **Current scope:** Practical ISL vocabulary recognition and English-to-sign video playback, with direct and group communication sessions.

---

## ✨ Highlights

| Capability | What it enables |
|---|---|
| **Sign → English** | Camera-based ISL recognition, gloss prediction, and natural-English output |
| **English → Sign** | English simplification into ISL glosses and sequential sign-video playback |
| **Real-time sessions** | WSS/JSON communication across direct and group rooms |
| **Four-digit room codes** | Simple session creation and joining |
| **Speech input & output** | Speech-to-text for hearing users and text-to-speech for sign users |
| **Call invitations** | Direct and group invitations with pending, accepted, declined, and missed states |
| **Chat history** | Person-based conversation grouping, per-message deletion, and clear-history support |
| **Account experience** | OTP verification, JWT login, password recovery, profiles, and contact management |
| **Adaptive interface** | Persistent light/dark themes and saved sign-in preferences |

---

## 🧭 Live Communication Flow

```mermaid
flowchart LR
    A[ISL User] -->|Camera video| B[Flutter Client]
    C[Hearing User] -->|Text or speech| B

    B -->|HTTPS upload| D[FastAPI Gateway]
    B <-->|Secure WebSocket| D

    D --> E[MediaPipe Hands]
    E --> F[Landmark normalization]
    F --> G[PyTorch LSTM]
    G --> H[ISL gloss]

    H --> I[Groq grammar correction]
    I --> J[Natural English]
    J -->|WSS broadcast| B

    C --> K[English-to-gloss NLP]
    K --> L[ISL video sequence]
    L -->|WSS broadcast| B

    D <--> M[(PostgreSQL / SQLite)]
    D <--> N[Contacts, OTP, sessions & history]

    style A fill:#6366F1,stroke:#4F46E5,color:#fff
    style C fill:#06B6D4,stroke:#0891B2,color:#fff
    style D fill:#111827,stroke:#374151,color:#fff
    style G fill:#EE4C2C,stroke:#C2410C,color:#fff
```

---

## 🏗️ System Architecture

### Client Layer

- Flutter and Dart application
- Responsive web and mobile interface
- Camera capture and sign recording
- Video sequencing
- Speech-to-text and text-to-speech
- WebSocket streaming
- SharedPreferences-based local persistence

### Intelligence Layer

- MediaPipe extraction of 21 hand landmarks
- 126 normalized hand features per frame
- Wrist-relative and scale-normalized hand geometry
- 30-frame temporal resampling
- Two-layer LSTM sequence classifier
- Motion and confidence gating
- Rule-based English/ISL gloss conversion
- Groq Llama grammar enhancement with local fallback

### Communication and Data Layer

- FastAPI REST endpoints
- WebSocket session manager
- JWT authentication
- SQLAlchemy ORM
- PostgreSQL for managed/cloud storage
- SQLite for local development
- OTP delivery through Brevo
- Dockerized CPU inference deployment

---

## 🔄 Translation Pipelines

### Sign to English

```text
Camera frames
  ↓
MediaPipe hand detection
  ↓
Left/right hand landmark extraction
  ↓
Wrist-relative normalization
  ↓
30-frame temporal resampling
  ↓
Motion variance and hand-visibility checks
  ↓
PyTorch LSTM classification
  ↓
Confidence validation
  ↓
ISL gloss
  ↓
NLP or Groq English correction
  ↓
Real-time text and speech
```

The recognizer rejects:

- Videos with insufficient detected landmarks
- Frames with no visible hand
- Static hand sequences
- Predictions below the configured confidence threshold

### English to ISL

```text
English sentence
  ↓
Cleaning and stop-word filtering
  ↓
ISL gloss generation
  ↓
One video asset per gloss term
  ↓
Sequential Flutter video playback
```

Example:

```text
Input:  "I am going to the market tomorrow"
Gloss:  "I GO MARKET TOMORROW"
Output: Three-word ISL sign-video sequence
```

---

## 🧠 Machine-Learning Implementation

The primary temporal model is a PyTorch LSTM:

| Component | Configuration |
|---|---|
| Input features | 126 per frame |
| Sequence length | 30 frames |
| Hidden size | 64 |
| LSTM layers | 2 |
| Dropout | 0.3 |
| Optimizer | Adam |
| Learning rate | 0.001 |
| Batch size | 16 |
| Maximum epochs | 50 |
| Training mode | Best validation checkpoint |

The training pipeline:

1. Loads normalized `.npy` landmark sequences.
2. Encodes sign labels.
3. Creates stratified train, validation, and test splits.
4. Applies random temporal windows or zero-padding.
5. Trains on a CPU or CUDA device.
6. Saves the best validation checkpoint.
7. Saves the label set for inference.

Model artifacts are stored in [`ml/models/`](/c:/Users/abian/isl-english-communication/ml/models).

---

## 🗂️ Dataset

The repository includes raw videos, processed landmarks, metadata, NumPy training sequences, and sign-video assets.

The normalized label set contains 40 gloss categories, including greetings, common actions, emotions, pronouns, time words, and essential phrases:

```text
hello · help · please · sorry · eat · drink · go · love · happy · sad
morning · afternoon · night · today · tomorrow · yesterday
i · me · my · you · your · we · they · yes · no
```

The metadata records video ID, source path, gloss, split, FPS, dimensions, and frame count.

For local landmark preparation and model training:

```bash
python create_mini_dataset.py
python generate_metadata.py
python ml/train_model.py
```

> Dataset and model quality depend on recording diversity, signer consistency, camera angle, lighting, and environment.

---

## 📱 Product Features

### Communication

- Bidirectional sign-to-text and text-to-sign translation
- Direct session rooms
- Multi-contact group rooms
- Live WebSocket message delivery
- Session participant status
- English text-to-speech
- Spoken text-to-ISL conversion
- Sequential sign-video playback

### Contacts and Invitations

- Add, search, and remove contacts
- Direct call invitations
- Group call invitations
- Incoming-call notification center
- Missed-call expiration after 60 seconds
- Decline, accept, and read states
- Shared names and profile images

### Accounts

- Name and email registration
- Six-digit email OTP verification
- JWT-based login
- Password recovery
- Local saved-name suggestions
- Profile name and photo updates
- OTP-confirmed account deletion

### History and Settings

- Latest activity conversation sorting
- Chronological message threads
- Per-message deletion
- Clear-all-history action
- Persistent dark/light mode
- Persistent TTS setting
- Local sign-in suggestions

### Security and Data

- Bcrypt password hashing
- JWT access tokens
- SQLAlchemy-backed storage
- OTP validation
- Authenticated profile and history operations
- PostgreSQL or SQLite database support

---

## 🧱 Technology Stack

| Area | Technologies |
|---|---|
| Mobile and web client | Flutter, Dart |
| State management | Provider |
| Local storage | Shared Preferences |
| Camera | Flutter Camera package |
| Video playback | video_player |
| Speech input | speech_to_text |
| Speech output | flutter_tts |
| Backend | Python, FastAPI, Uvicorn |
| Authentication | JWT, OAuth2 bearer, Passlib/Bcrypt |
| Database | PostgreSQL, SQLite, SQLAlchemy |
| Real-time transport | WebSockets |
| Computer vision | MediaPipe Hands, OpenCV |
| Deep learning | PyTorch LSTM |
| NLP/LLM | Groq, Llama models, rule-based gloss converter |
| Email delivery | Brevo |
| Packaging | Docker |
| Cloud deployment | Render |

---

## 🚀 Getting Started

### Prerequisites

- Python 3.11+
- Flutter SDK 3.x
- Dart SDK 3.x
- PostgreSQL for cloud-like database behavior
- Chrome or Edge for Flutter Web
- A webcam for browser sign capture

---

## 🔧 Backend Setup

Clone the repository:

```bash
git clone https://github.com/Angel5326/isl-english-communication.git
cd isl-english-communication
```

Create and activate a virtual environment:

```bash
# Windows
python -m venv .venv
.venv\Scripts\activate

# macOS/Linux
python3 -m venv .venv
source .venv/bin/activate
```

Install dependencies:

```bash
pip install -r backend/requirements.txt
```

Configure environment variables:

```env
DATABASE_URL=sqlite:///./handytalk.db
GROQ_API_KEY=your_optional_groq_api_key
BREVO_API_KEY=your_optional_brevo_api_key
```

Start the server:

```bash
uvicorn backend.app.main:app --host 0.0.0.0 --port 8000 --reload
```

Open:

- API: `http://localhost:8000`
- Swagger documentation: `http://localhost:8000/docs`
- ReDoc: `http://localhost:8000/redoc`

---

## 📲 Flutter Client Setup

```bash
cd new_flutter_app
flutter pub get
flutter run -d chrome
```

For Windows, Android, or other supported targets:

```bash
flutter devices
flutter run -d <device-id>
```

The client currently contains a deployed backend URL, so confirm the API and WebSocket base values match the environment you are using.

---

## 🐳 Docker Deployment

Build the API image:

```bash
docker build -t handy-talk-api .
```

Run the container:

```bash
docker run --rm -p 8000:8000 \
  -e DATABASE_URL="sqlite:///./handytalk.db" \
  -e GROQ_API_KEY="your_groq_api_key" \
  -e BREVO_API_KEY="your_brevo_api_key" \
  handy-talk-api
```

The Docker image uses Python 3.11, CPU-only PyTorch, MediaPipe/OpenCV system dependencies, FastAPI, Uvicorn, and the application ML model folder.

---

## 🔌 API Overview

| Method | Endpoint | Purpose |
|---|---|---|
| `POST` | `/api/register` | Register a user |
| `POST` | `/api/verify-otp` | Verify an account |
| `POST` | `/api/login` | Authenticate and receive a JWT |
| `GET` | `/api/user/profile` | Get the current profile |
| `PUT` | `/api/user/profile` | Update name or profile image |
| `POST` | `/api/forgot-password` | Send a password-reset OTP |
| `POST` | `/api/reset-password` | Reset a password |
| `POST` | `/api/account/delete/request` | Request account deletion |
| `POST` | `/api/account/delete/confirm` | Confirm account deletion |
| `POST` | `/api/contacts/add` | Add a contact |
| `GET` | `/api/contacts` | List contacts |
| `DELETE` | `/api/contacts/{email}` | Remove a contact |
| `POST` | `/api/chat/save` | Save a chat message |
| `GET` | `/api/chat/history` | Get chat history |
| `DELETE` | `/api/chat/history/{id}` | Delete one message |
| `DELETE` | `/api/chat/history/clear/all` | Clear current-user history |
| `POST` | `/api/session/create` | Create a session |
| `POST` | `/api/session/join` | Join a session |
| `POST` | `/api/session/invite` | Invite a contact |
| `POST` | `/api/session/group-invite` | Invite multiple contacts |
| `GET` | `/api/session/{code}/status` | Read session status |
| `GET` | `/api/notifications` | Read call invitations |
| `POST` | `/api/notifications/{id}/read` | Mark an invitation as read |
| `POST` | `/api/notifications/{id}/decline` | Decline an invitation |
| `POST` | `/api/predict-sign` | Predict an uploaded sign video |
| `POST` | `/api/translate-gloss` | Convert ISL gloss to English |
| `POST` | `/api/english-to-isl` | Convert English to ISL gloss/video names |
| `WS` | `/ws/{session}/{user}` | Join a real-time session |

Interactive API documentation is available from FastAPI at `/docs`.

---

## 🧪 Testing

Backend tests cover session validation, direct and group collaboration, invitations, missed/declined/accepted states, profile synchronization, chat history, login behavior, and account deletion.

Run the backend unit tests:

```bash
python -m unittest discover -s backend/tests -v
```

Run Flutter tests:

```bash
cd new_flutter_app
flutter test
```

> The bundled widget test is currently a framework-generated starter test and should be replaced with product-level tests for authentication, sessions, history, and translation behavior.

---

## 📁 Repository Layout

```text
.
├── backend/
│   ├── app/
│   │   ├── api/            # Endpoint modules
│   │   ├── core/           # Core utilities
│   │   ├── models/         # Pydantic schemas
│   │   ├── nlp/            # English/gloss conversions
│   │   ├── services/       # Recognition and session services
│   │   └── main.py         # FastAPI application
│   └── tests/              # Backend unit tests
├── new_flutter_app/
│   ├── lib/
│   │   ├── screens/        # Authentication and communication UI
│   │   ├── providers/      # Theme state
│   │   ├── services/       # Camera and device services
│   │   └── widgets/        # Reusable UI components
│   └── test/               # Flutter tests
├── ml/
│   ├── training/           # Training support
│   ├── inference/          # Inference and matching utilities
│   ├── preprocessing/      # Data preparation
│   ├── evaluation/         # Model evaluation
│   └── models/             # Checkpoints and label files
├── dataset/
│   ├── raw/                # Source videos
│   ├── processed/          # Processed landmarks
│   ├── npy_signs/          # Training sequences
│   └── metadata/           # Dataset manifest
└── Dockerfile
```

---

## ⚠️ Current Limitations

- Recognition quality varies with lighting, camera angle, clothing, and signer position.
- The current vocabulary is limited to the trained label set.
- Most recognition paths use CPU-based cloud inference.
- Camera permissions differ across browsers and mobile platforms.
- The in-app invitation system does not replace operating-system push notifications.
- Group sessions provide translation and text exchange, not native WebRTC audio/video conferencing.
- The active chat session is not end-to-end encrypted.
- Model accuracy must be measured on diverse, real-world signer populations.
- A “no sign” detector is not a complete substitute for continuous sign-sequence segmentation.

These boundaries are documented so the system can be evaluated and improved responsibly.

---

## 🛣️ Advanced Roadmap

### Near Term

- Automated accuracy and latency benchmarks
- Continuous signer-independent test sets
- Expanded and region-balanced ISL vocabulary
- Production push notification provider
- Offline model packaging
- Improved continuous sign segmentation
- Event and error observability

### Future Evolution

- TensorFlow Lite or ONNX Runtime mobile inference
- Edge processing for lower latency
- Two-way WebRTC audio/video calls
- Sentence-level sign language generation
- Multilingual NLP support
- Federated or privacy-preserving model updates
- Large-vocabulary temporal gesture recognition
- Community and expert-curated sign datasets
- Accessibility-focused sign gloss editing

---

## 🔐 Environment Variables

| Variable | Required | Purpose |
|---|---:|---|
| `DATABASE_URL` | No | SQLAlchemy database URL; defaults to local SQLite |
| `GROQ_API_KEY` | No | Enables Groq grammar correction |
| `BREVO_API_KEY` | No | Enables OTP email delivery through Brevo |
| `PORT` | No | Container/server port; defaults to `8000` |

When external keys are unavailable, the app should continue operating through local fallbacks where configured.

---

## 🤝 Contributing

Contributions should improve accessibility, model robustness, communication reliability, or user experience.

Before submitting:

1. Create a focused feature or bug-fix branch.
2. Add or update relevant tests.
3. Run backend and Flutter test suites.
4. Document any new environment variables or API behavior.
5. Preserve separation between recognition, NLP, transport, and UI layers.
6. Avoid committing credentials or private dataset information.

---

## 🙏 Acknowledgements

Handy Talk is a software-engineering project focused on inclusive communication and practical assistive technology. Special thanks to the open-source communities behind:

- Flutter
- FastAPI
- PyTorch
- MediaPipe
- OpenCV
- SQLAlchemy
- PostgreSQL
- Render

---

<div align="center">

### Every sign deserves to be heard.

**Built with purpose. Designed for inclusion. Powered by AI.**

[Live Application](https://handy-talk.onrender.com) · [Repository](https://github.com/Angel5326/isl-english-communication)

</div>
