"""Enable native Apple sign-in for OnAgents only. Run in the TestFlight environment."""
import json
from urllib.parse import urlencode

from assign_testflight_group import AscClient

BUNDLE = "dev.looopmax.onagents"
CAPABILITY = "SIGN_IN_WITH_APPLE"


def reason(response):
    try:
        error = json.loads(response)["errors"][0]
        return str(error.get("code")) + " " + str(error.get("detail", ""))[:240]
    except (TypeError, KeyError, IndexError, ValueError):
        return "unexpected response"


def ensure(client):
    status, result = client.request("GET", "/v1/bundleIds?" + urlencode({"filter[identifier]": BUNDLE, "include": "bundleIdCapabilities"}))
    if status != 200:
        raise RuntimeError(f"Cannot inspect OnAgents bundle identifier (HTTP {status}): {reason(result)}")
    matches = [item for item in result["data"] if item["attributes"]["identifier"] == BUNDLE
               and item["attributes"]["platform"] in ("IOS", "UNIVERSAL")]
    if len(matches) != 1:
        raise RuntimeError("Expected one exact OnAgents iOS bundle identifier")
    identifier = matches[0]["id"]

    if not any(item["type"] == "bundleIdCapabilities" and
               item["attributes"]["capabilityType"] == CAPABILITY
               for item in result.get("included", [])):
        status, response = client.request("POST", "/v1/bundleIdCapabilities", {"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": CAPABILITY, "settings": [{
                "key": "APPLE_ID_AUTH_APP_CONSENT",
                "options": [{"key": "PRIMARY_APP_CONSENT", "enabled": True}],
            }]},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": identifier}}},
        }})
        if status != 201 or response["data"]["attributes"]["capabilityType"] != CAPABILITY:
            raise RuntimeError(f"Apple sign-in capability not confirmed (HTTP {status}): {reason(response)}")
    print("Sign in with Apple enabled for", BUNDLE)


if __name__ == "__main__":
    client = AscClient()
    try:
        ensure(client)
    finally:
        client.close()
