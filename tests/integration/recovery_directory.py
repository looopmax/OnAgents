"""A disposable directory in the participant's isolated network namespace."""
import json
import sys
from pathlib import Path
from urllib.request import Request, urlopen

from account_fixture import ANON_KEY, AccountFixture


def main() -> None:
    home = Path(sys.argv[1])
    with AccountFixture() as fx:
        session = json.loads(fx.sign_in(home, "shared").read_text())
        # Only the mock directory is synthetic. The two paired Hosts and
        # the unpaired device on the first suggested address are real.
        for line in sys.stdin:
            data = json.loads(line)
            request = Request(
                fx.url + "/rest/v1/devices",
                method="POST",
                headers={
                    "apikey": ANON_KEY,
                    "Authorization": "Bearer " + session["access_token"],
                    "Content-Type": "application/json",
                },
                data=json.dumps({
                    "cert_sha256": data["manager"],
                    "space_id": data["space"],
                    "endpoints": data["endpoints"],
                    "name": "书房主机",
                }).encode(),
            )
            with urlopen(request, timeout=3) as response:
                if response.status not in (200, 201):
                    raise RuntimeError("could not prepare account directory")
            print("ready", flush=True)


if __name__ == "__main__":
    main()
