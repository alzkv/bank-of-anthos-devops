"""
Tests for frontend
"""

import os
import tempfile
import unittest
from unittest.mock import patch

from frontend.frontend import create_app


class TestFrontend(unittest.TestCase):
    """Basic route tests for the frontend service"""

    @classmethod
    def setUpClass(cls):
        key = tempfile.NamedTemporaryFile('w', suffix='.pub', delete=False)
        key.write('test-public-key')
        key.close()
        cls.key_path = key.name
        env = {
            'VERSION': 'v-test',
            'PUB_KEY_PATH': cls.key_path,
            'ENABLE_TRACING': 'false',
            'TRANSACTIONS_API_ADDR': 'ledgerwriter:8080',
            'USERSERVICE_API_ADDR': 'userservice:8080',
            'BALANCES_API_ADDR': 'balancereader:8080',
            'HISTORY_API_ADDR': 'transactionhistory:8080',
            'CONTACTS_API_ADDR': 'contacts:8080',
            'LOCAL_ROUTING_NUM': '883745000',
            'BANK_NAME': 'Bank of Anthos',
        }
        cls.env_patcher = patch.dict(os.environ, env)
        cls.env_patcher.start()
        cls.app = create_app()
        cls.app.testing = True

    @classmethod
    def tearDownClass(cls):
        cls.env_patcher.stop()
        os.remove(cls.key_path)

    def setUp(self):
        self.client = self.app.test_client()

    def test_version(self):
        """/version returns the VERSION env variable"""
        resp = self.client.get('/version')
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.get_data(as_text=True), 'v-test')

    def test_ready(self):
        """/ready reports readiness"""
        resp = self.client.get('/ready')
        self.assertEqual(resp.status_code, 200)

    def test_root_unauthenticated_renders_login(self):
        """/ without a token renders the login page"""
        resp = self.client.get('/')
        self.assertEqual(resp.status_code, 200)

    def test_home_without_token_redirects_to_login(self):
        """Unauthenticated /home redirects to /login"""
        resp = self.client.get('/home')
        self.assertEqual(resp.status_code, 302)
        self.assertIn('/login', resp.headers['Location'])

    def test_login_page(self):
        """Login page renders"""
        resp = self.client.get('/login')
        self.assertEqual(resp.status_code, 200)

    def test_signup_page(self):
        """Signup page renders"""
        resp = self.client.get('/signup')
        self.assertEqual(resp.status_code, 200)

    def test_logout_redirects(self):
        """POST /logout redirects"""
        resp = self.client.post('/logout')
        self.assertEqual(resp.status_code, 302)

    def test_unknown_route_404(self):
        """Unknown route gives 404"""
        resp = self.client.get('/no-such-page')
        self.assertEqual(resp.status_code, 404)
