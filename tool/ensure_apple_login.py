"""Enable native Apple sign-in for OnAgents only. Run in the TestFlight environment."""
from assign_testflight_group import AscClient

BUNDLE = "dev.looopmax.onagents"
CAPABILITY = "SIGN_IN_WITH_APPLE"


def ensure(client):
    status, result = client.request("GET", "/v1/bundleIds?filter[identifier]=" + BUNDLE)
    if status != 200:
        raise RuntimeError(f"Cannot inspect OnAgents bundle identifier (HTTP {status})")
    matches = [item for item in result["data"] if item["attributes"]["identifier"] == BUNDLE
               and item["attributes"]["platform"] in ("IOS", "UNIVERSAL")]
    if len(matches) != 1:
        raise RuntimeError("Expected one exact OnAgents iOS bundle identifier")
    identifier = matches[0]["id"]

    def enabled():
        path = f"/v1/bundleIds/{identifier}/bundleIdCapabilities?limit=200"
        code, response = client.request("GET", path)
        if code != 200:
            raise RuntimeError(f"Cannot inspect OnAgents capabilities (HTTP {code})")
        return any(c["attributes"]["capabilityType"] == CAPABILITY for c in response["data"])

    if not enabled():
        status, _ = client.request("POST", "/v1/bundleIdCapabilities", {"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": CAPABILITY, "settings": [{
                "key": "APPLE_ID_AUTH_APP_CONSENT",
                "options": [{"key": "PRIMARY_APP_CONSENT", "enabled": True}],
            }]},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": identifier}}},
        }})
        if not enabled():
            raise RuntimeError(f"Apple sign-in capability not confirmed (HTTP {status})")
    print("Sign in with Apple enabled for", BUNDLE)


if __name__ == "__main__":
    client = AscClient()
    try:
        ensure(client)
    finally:
        client.close()
