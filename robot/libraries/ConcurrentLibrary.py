"""Robot Framework library for concurrent HTTP request testing."""

import concurrent.futures
import requests
from requests.auth import HTTPBasicAuth


class ConcurrentLibrary:

    ROBOT_LIBRARY_SCOPE = "GLOBAL"

    def fire_concurrent_deposits(
        self, base_url, user_id, amount, idempotency_key, username, password, count=5
    ):
        """Fire `count` deposit requests in parallel using the same idempotency key.

        All threads race to be the first writer; the rest become idempotent replays.
        """
        auth = HTTPBasicAuth(username, password)
        count = int(count)
        amount = float(amount)

        def do(i):
            return requests.post(
                f"{base_url}/wallets/{user_id}/deposit",
                json={"amount": amount},
                headers={"Idempotency-Key": str(idempotency_key)},
                auth=auth,
                timeout=15,
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=count) as ex:
            futures = [ex.submit(do, i) for i in range(count)]
            return [f.result() for f in concurrent.futures.as_completed(futures)]

    def fire_concurrent_trades(
        self, base_url, user_id, amount, username, password, count=5
    ):
        """Fire `count` trade requests in parallel, each with a unique idempotency key.

        Threads compete for the wallet lock; those that arrive after the balance is
        exhausted receive 422.
        """
        auth = HTTPBasicAuth(username, password)
        count = int(count)
        amount = float(amount)

        def do(i):
            return requests.post(
                f"{base_url}/wallets/{user_id}/trade",
                json={"amount": amount},
                headers={"Idempotency-Key": f"race-trade-{user_id}-{i}"},
                auth=auth,
                timeout=15,
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=count) as ex:
            futures = [ex.submit(do, i) for i in range(count)]
            return [f.result() for f in concurrent.futures.as_completed(futures)]

    def fire_concurrent_wallet_creations(
        self, base_url, user_id, username, password, count=5
    ):
        """Fire `count` wallet-creation requests in parallel for the same user.

        The primary-key constraint ensures at most one INSERT succeeds.
        """
        auth = HTTPBasicAuth(username, password)
        count = int(count)

        def do(i):
            return requests.post(
                f"{base_url}/wallets/{user_id}",
                auth=auth,
                timeout=15,
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=count) as ex:
            futures = [ex.submit(do, i) for i in range(count)]
            return [f.result() for f in concurrent.futures.as_completed(futures)]

    def fire_concurrent_deposits_with_unique_keys(
        self, base_url, user_id, amount, idempotency_keys, username, password
    ):
        """Fire one deposit per key in parallel, each with a distinct idempotency key.

        Every request is a genuine new operation; no replay should occur.
        """
        auth = HTTPBasicAuth(username, password)
        amount = float(amount)
        keys = list(idempotency_keys)

        def do(key):
            return requests.post(
                f"{base_url}/wallets/{user_id}/deposit",
                json={"amount": amount},
                headers={"Idempotency-Key": str(key)},
                auth=auth,
                timeout=15,
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=len(keys)) as ex:
            futures = [ex.submit(do, k) for k in keys]
            return [f.result() for f in concurrent.futures.as_completed(futures)]

    def fire_concurrent_wallet_creations_for_unique_users(
        self, base_url, user_ids, username, password
    ):
        """Create one wallet per user ID in parallel — all should succeed with 201."""
        auth = HTTPBasicAuth(username, password)
        uids = list(user_ids)

        def do(uid):
            return requests.post(f"{base_url}/wallets/{uid}", auth=auth, timeout=15)

        with concurrent.futures.ThreadPoolExecutor(max_workers=len(uids)) as ex:
            futures = [ex.submit(do, uid) for uid in uids]
            return [f.result() for f in concurrent.futures.as_completed(futures)]

    def count_responses_with_status(self, responses, status_code):
        """Return the number of responses that have the given HTTP status code."""
        return sum(1 for r in responses if r.status_code == int(status_code))

    def all_responses_have_status(self, responses, status_code):
        """Return True if every response has the given HTTP status code."""
        return all(r.status_code == int(status_code) for r in responses)
