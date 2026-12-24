from django.contrib.auth.models import User
from django.utils import timezone
from rest_framework.test import APITestCase

from .models import Profile, SosLog


class SosLogTests(APITestCase):
    url = "/api/v1/accounts/sos-log/"

    def setUp(self):
        self.profile = self.login("a")

    def login(self, name):
        user = User.objects.create_user(username=name, password="x")
        profile, _ = Profile.objects.get_or_create(user=user, defaults={"firebase_uid": name})
        self.client.force_authenticate(User.objects.get(pk=user.pk))
        return profile

    def send(self, client_id):
        return self.client.post(self.url, {
            "location_lat": 28.6, "location_lng": 77.2,
            "triggered_at": timezone.now().isoformat(), "client_id": client_id,
        }, format="json")

    def test_same_event_is_saved_once(self):
        self.assertEqual(self.send("e1").status_code, 201)
        self.assertEqual(self.send("e1").status_code, 200)
        self.assertEqual(SosLog.objects.count(), 1)

    def test_two_users_may_use_the_same_id(self):
        self.send("e1")
        self.login("b")
        self.assertEqual(self.send("e1").status_code, 201)

    def test_cancel_resolves_only_that_event(self):
        self.send("e1")
        self.send("e2")
        self.client.post(self.url + "cancel/", {"client_id": "e1"}, format="json")
        self.assertIsNotNone(SosLog.objects.get(client_id="e1").resolved_at)
        self.assertIsNone(SosLog.objects.get(client_id="e2").resolved_at)
