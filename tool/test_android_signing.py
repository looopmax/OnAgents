"""Exercise the Android distribution policy without a keystore or SDK."""

import unittest

from client_config import client_version
from sign_android import OFFSETS, check_certificate, check_version, fingerprint


class AndroidDistribution(unittest.TestCase):
    pin = "0f" * 32
    valid = (
        "Verified using v1 scheme (JAR signing): false\n"
        "Verified using v2 scheme (APK Signature Scheme v2): true\n"
        "Signer #1 certificate DN: CN=Example\n"
        f"Signer #1 certificate SHA-256 digest: {pin}\n"
    )

    def test_certificate_pin(self):
        self.assertEqual(fingerprint(":".join(["0F"] * 32)), self.pin)
        check_certificate(self.valid, self.pin)
        for value in ["", "0f" * 31, "G0" * 32, self.pin + "\n"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                fingerprint(value)

    def test_reject_untrusted_or_weak_distribution(self):
        for bad in [
            self.valid.replace(self.pin, "ab" * 32),
            self.valid.replace("CN=Example", "C=US, O=Android, CN=Android Debug"),
            self.valid.replace(": true", ": false"),
            self.valid + f"Signer #2 certificate SHA-256 digest: {self.pin}\n",
            self.valid.replace("SHA-256", "MD5"),
        ]:
            with self.subTest(report=bad), self.assertRaises(ValueError):
                check_certificate(bad, self.pin)

    def test_split_identity(self):
        version, build = client_version()
        for abi, offset in OFFSETS.items():
            badge = (
                f"package: name='dev.looopmax.onagents' versionCode='{offset + build}' "
                f"versionName='{version}' platformBuildVersionName='16'\n"
                "uses-permission: name='android.permission.INTERNET'\n"
                "uses-permission: name='dev.looopmax.onagents.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'\n"
            )
            check_version(badge, abi)
            check_version(
                badge + "uses-permission: name='android.permission.REQUEST_INSTALL_PACKAGES'\n",
                abi,
            )
            for bad in [
                badge.replace(str(offset + build), str(offset + build - 1)),
                badge.replace("dev.looopmax.", "dev.other."),
                badge.replace("INTERNET", "CAMERA"),
                badge + "uses-permission-sdk-23: name='android.permission.READ_CONTACTS'\n",
            ]:
                with self.subTest(abi=abi, badge=bad), self.assertRaises(ValueError):
                    check_version(bad, abi)


if __name__ == "__main__":
    unittest.main()
