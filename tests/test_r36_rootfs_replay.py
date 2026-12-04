import importlib.util
import hashlib
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("replay", ROOT / "scripts/verify_r36_rootfs_replay.py")
replay = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(replay)


class R36Replay(unittest.TestCase):
    def test_inventory_bytes_and_exceptions(self):
        data = replay.pinned_bytes(replay.INVENTORY, replay.INVENTORY_SHA, 13646)
        rows = replay.inventory(data)
        self.assertEqual(len(rows), 696)
        self.assertEqual(rows["gnome-shell"], "1:51.2-1")
        self.assertEqual(rows[replay.KERNEL_NAME], replay.KERNEL["version"])
        with self.assertRaisesRegex(ValueError, "duplicate"):
            replay.inventory(data + b"gnome-shell 1:51.2-1\n")
        with self.assertRaisesRegex(ValueError, "wrong R36 inventory"):
            replay.inventory(data.replace(b"gnome-shell 1:51.2-1", b"gnome-shell 1:51.2-2"))

    def test_bad_database_never_parses(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = Path(tmp) / "core.db"
            db.write_bytes(b"wrong catalog")
            with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                replay.resolve(db.parent)

    def test_cache_missing_valid_and_same_size_tampered(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            original = b"arch package bytes"
            key = hashlib.sha256(original).hexdigest()
            manifest = {"packages": {"fixture": {"sha256": key, "size": len(original)}}}
            self.assertEqual(replay.verify_cache(manifest, root), ["fixture"])
            obj = root / key
            obj.write_bytes(original)
            self.assertEqual(replay.verify_cache(manifest, root), [])
            obj.write_bytes(b"ARCH" + original[4:])
            with self.assertRaisesRegex(ValueError, "cached SHA-256 mismatch"):
                replay.verify_cache(manifest, root)


if __name__ == "__main__":
    unittest.main()
