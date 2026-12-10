"""SQLite v8 baseline regression tests; standard library only.

Run from repository root:
    python -m unittest discover -s tests -v

These tests validate the supplied SQL schema and SQLite-level invariants.
They do not claim that a Flutter/Dart database or backup service exists.
"""
from __future__ import annotations

import hashlib
import sqlite3
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = ROOT / "database" / "schema" / "supermarket_erp_sqlite_schema_v8.sql"
EXPECTED_SHA256 = "9de0375306fa2e0cb0fae31abf2ef50608a340d6cec6a42462a1fd091512ea53"


def open_database(path: Path) -> sqlite3.Connection:
    connection = sqlite3.connect(path)
    connection.execute("PRAGMA foreign_keys=ON")
    enabled = connection.execute("PRAGMA foreign_keys").fetchone()[0]
    if enabled != 1:
        connection.close()
        raise RuntimeError("SQLite foreign-key enforcement could not be enabled")
    return connection


class SQLiteSchemaV8Tests(unittest.TestCase):
    def setUp(self) -> None:
        self.temp_dir = tempfile.TemporaryDirectory()
        self.db_path = Path(self.temp_dir.name) / "baseline.sqlite"
        self.connection = open_database(self.db_path)
        self.connection.executescript(SCHEMA.read_text(encoding="utf-8"))

    def tearDown(self) -> None:
        self.connection.close()
        self.temp_dir.cleanup()

    def test_source_hash_and_schema_version_are_pinned(self) -> None:
        digest = hashlib.sha256(SCHEMA.read_bytes()).hexdigest()
        self.assertEqual(EXPECTED_SHA256, digest)
        self.assertEqual(8, self.connection.execute("PRAGMA user_version").fetchone()[0])

    def test_expected_schema_object_counts(self) -> None:
        counts = dict(self.connection.execute(
            "SELECT type, COUNT(*) FROM sqlite_master "
            "WHERE name NOT LIKE 'sqlite_%' GROUP BY type"
        ))
        self.assertEqual(90, counts.get("table"))
        self.assertEqual(60, counts.get("index"))
        self.assertEqual(107, counts.get("trigger"))
        self.assertEqual(11, counts.get("view"))

    def test_integrity_foreign_keys_and_wal(self) -> None:
        self.assertEqual(
            [("ok",)],
            self.connection.execute("PRAGMA integrity_check").fetchall(),
        )
        self.assertEqual(
            [],
            self.connection.execute("PRAGMA foreign_key_check").fetchall(),
        )
        self.assertEqual(
            1,
            self.connection.execute("PRAGMA foreign_keys").fetchone()[0],
        )
        self.assertEqual(
            "wal",
            self.connection.execute("PRAGMA journal_mode").fetchone()[0].lower(),
        )

    def test_seed_data_is_present(self) -> None:
        expected = {
            "branches": 1,
            "roles": 7,
            "role_permissions": 44,
            "cash_accounts": 6,
            "chart_of_accounts": 26,
            "currencies": 3,
            "currency_exchange_rates": 1,
            "expense_categories": 6,
            "feature_flags": 4,
            "system_settings": 35,
            "warehouses": 2,
        }
        for table, count in expected.items():
            with self.subTest(table=table):
                actual = self.connection.execute(
                    f'SELECT COUNT(*) FROM "{table}"'
                ).fetchone()[0]
                self.assertEqual(count, actual)

    def test_reopening_existing_v8_preserves_user_data(self) -> None:
        self.connection.execute(
            "UPDATE system_settings SET setting_value='persisted-value' "
            "WHERE setting_key='general.business_name'"
        )
        self.connection.commit()
        self.connection.close()
        reopened = open_database(self.db_path)
        try:
            self.assertEqual(8, reopened.execute("PRAGMA user_version").fetchone()[0])
            self.assertEqual(
                "persisted-value",
                reopened.execute(
                    "SELECT setting_value FROM system_settings "
                    "WHERE setting_key='general.business_name' LIMIT 1"
                ).fetchone()[0],
            )
            self.assertEqual(1, reopened.execute("SELECT COUNT(*) FROM branches").fetchone()[0])
        finally:
            reopened.close()
        self.connection = open_database(self.db_path)

    def test_foreign_key_violation_is_rejected(self) -> None:
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute(
                "INSERT INTO journal_lines "
                "(journal_entry_id, account_id, dr_amount, cr_amount) "
                "VALUES ('missing-entry', 'missing-account', 1, 0)"
            )

    def test_journal_must_balance_and_posted_lines_are_locked(self) -> None:
        account_ids = ("test-account-debit", "test-account-credit")
        self.connection.executemany(
            "INSERT INTO chart_of_accounts(id, code, name_ar, account_type) "
            "VALUES (?, ?, ?, 'ASSET')",
            [
                (account_ids[0], "TEST-D", "اختبار مدين"),
                (account_ids[1], "TEST-C", "اختبار دائن"),
            ],
        )
        self.connection.execute(
            "INSERT INTO journal_entries(id, description) VALUES ('test-entry', 'guard test')"
        )
        self.connection.execute(
            "INSERT INTO journal_lines(journal_entry_id, account_id, dr_amount, cr_amount) "
            "VALUES ('test-entry', ?, 100, 0)",
            (account_ids[0],),
        )
        self.connection.execute(
            "INSERT INTO journal_lines(journal_entry_id, account_id, dr_amount, cr_amount) "
            "VALUES ('test-entry', ?, 0, 50)",
            (account_ids[1],),
        )
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute(
                "UPDATE journal_entries SET is_posted=1 WHERE id='test-entry'"
            )

        self.connection.execute(
            "UPDATE journal_lines SET cr_amount=100 "
            "WHERE journal_entry_id='test-entry' AND account_id=?",
            (account_ids[1],),
        )
        self.connection.execute(
            "UPDATE journal_entries SET is_posted=1 WHERE id='test-entry'"
        )
        with self.assertRaises(sqlite3.IntegrityError):
            self.connection.execute(
                "INSERT INTO journal_lines(journal_entry_id, account_id, dr_amount, cr_amount) "
                "VALUES ('test-entry', ?, 1, 0)",
                (account_ids[0],),
            )
        self.assertEqual(
            1,
            self.connection.execute(
                "SELECT is_posted FROM journal_entries WHERE id='test-entry'"
            ).fetchone()[0],
        )

    def test_revoking_membership_ends_active_branch_sessions(self) -> None:
        branch_id = self.connection.execute(
            "SELECT id FROM branches WHERE is_main=1 LIMIT 1"
        ).fetchone()[0]
        role_id = self.connection.execute(
            "SELECT id FROM roles WHERE code='OWNER' LIMIT 1"
        ).fetchone()[0]
        self.connection.execute(
            "INSERT INTO users(id, firebase_uid, branch_id, role_id, full_name) "
            "VALUES ('test-user', 'firebase-test-user', ?, ?, 'Test User')",
            (branch_id, role_id),
        )
        membership = self.connection.execute(
            "SELECT id FROM user_branch_memberships "
            "WHERE user_id='test-user' AND branch_id=? AND is_active=1",
            (branch_id,),
        ).fetchone()
        self.assertIsNotNone(membership)
        self.connection.execute(
            "INSERT INTO active_branch_sessions(id, user_id, branch_id) "
            "VALUES ('test-session', 'test-user', ?)",
            (branch_id,),
        )
        self.connection.execute(
            "UPDATE user_branch_memberships SET is_active=0, "
            "revoked_at=strftime('%Y-%m-%dT%H:%M:%fZ','now') "
            "WHERE id=?",
            (membership[0],),
        )
        session = self.connection.execute(
            "SELECT is_active, ended_at FROM active_branch_sessions "
            "WHERE id='test-session'"
        ).fetchone()
        self.assertEqual(0, session[0])
        self.assertIsNotNone(session[1])

    def test_online_backup_snapshot_and_restore_preserve_schema(self) -> None:
        original_name = self.connection.execute(
            "SELECT setting_value FROM system_settings "
            "WHERE setting_key='general.business_name' LIMIT 1"
        ).fetchone()[0]
        backup_path = Path(self.temp_dir.name) / "snapshot.sqlite"
        restore_path = Path(self.temp_dir.name) / "restored.sqlite"

        backup_connection = sqlite3.connect(backup_path)
        self.connection.backup(backup_connection)
        backup_connection.close()

        digest = hashlib.sha256(backup_path.read_bytes()).hexdigest()
        self.assertEqual(64, len(digest))

        self.connection.execute(
            "UPDATE system_settings SET setting_value='mutated-after-backup' "
            "WHERE setting_key='general.business_name'"
        )
        self.connection.commit()

        restored = open_database(restore_path)
        pre_restore_path = Path(self.temp_dir.name) / "pre-restore.sqlite"
        try:
            restored.execute("CREATE TABLE restore_marker(value TEXT)")
            restored.execute("INSERT INTO restore_marker(value) VALUES ('preserve-me')")
            restored.commit()
            pre_restore = sqlite3.connect(pre_restore_path)
            restored.backup(pre_restore)
            pre_restore.close()

            snapshot = sqlite3.connect(backup_path)
            snapshot.backup(restored)
            snapshot.close()
            pre_restore_check = sqlite3.connect(pre_restore_path)
            try:
                self.assertEqual(
                    "preserve-me",
                    pre_restore_check.execute(
                        "SELECT value FROM restore_marker"
                    ).fetchone()[0],
                )
            finally:
                pre_restore_check.close()
            self.assertEqual(
                original_name,
                restored.execute(
                    "SELECT setting_value FROM system_settings "
                    "WHERE setting_key='general.business_name' LIMIT 1"
                ).fetchone()[0],
            )
            self.assertEqual(8, restored.execute("PRAGMA user_version").fetchone()[0])
            self.assertEqual([("ok",)], restored.execute("PRAGMA integrity_check").fetchall())
            self.assertEqual([], restored.execute("PRAGMA foreign_key_check").fetchall())
        finally:
            restored.close()


if __name__ == "__main__":
    unittest.main()
