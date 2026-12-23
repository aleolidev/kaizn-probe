# Prints each member of the JSON object in a file as one line: key, tab, raw JSON value.
import json
import sys

with open(sys.argv[1], "rb") as source:
    members = json.loads(source.read().decode("utf-8", "surrogatepass"))
if not isinstance(members, dict):
    sys.exit(1)
for key, value in members.items():
    sys.stdout.write("%s\t%s\n" % (json.dumps(key)[1:-1], json.dumps(value, separators=(",", ":"))))
