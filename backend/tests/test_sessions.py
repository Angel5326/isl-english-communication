import asyncio
import os
import unittest

os.environ.setdefault("DATABASE_URL", "sqlite://")

from fastapi import HTTPException

from backend.app import main


class SessionEndpointTests(unittest.TestCase):
    def setUp(self):
        self.db = main.SessionLocal()
        main.manager.sessions.clear()
        main.manager.connections.clear()

    def tearDown(self):
        self.db.close()

    def test_joining_unknown_code_does_not_create_room(self):
        with self.assertRaises(HTTPException) as error:
            asyncio.run(main.join_session(main.SessionJoin(session_id="1234", user_id="guest")))

        self.assertEqual(error.exception.status_code, 404)
        self.assertFalse(main.manager.session_exists("1234"))

    def test_joining_existing_code_adds_user_to_room(self):
        asyncio.run(main.create_session(main.SessionCreate(user_id="host", session_id="1234")))

        response = asyncio.run(main.join_session(
            main.SessionJoin(session_id="1234", user_id="guest"),
            self.db,
        ))

        self.assertEqual(response, {"status": "joined"})
        self.assertEqual(main.manager.sessions["1234"]["users"], {"host", "guest"})

    def test_custom_code_cannot_overwrite_existing_room(self):
        asyncio.run(main.create_session(main.SessionCreate(user_id="host", session_id="1234")))

        with self.assertRaises(HTTPException) as error:
            asyncio.run(main.create_session(main.SessionCreate(user_id="other", session_id="1234")))

        self.assertEqual(error.exception.status_code, 400)
        self.assertEqual(main.manager.sessions["1234"]["users"], {"host"})

    def test_join_rejects_non_four_digit_code(self):
        with self.assertRaises(HTTPException) as error:
            asyncio.run(main.join_session(main.SessionJoin(session_id="12x4", user_id="guest")))

        self.assertEqual(error.exception.status_code, 400)
