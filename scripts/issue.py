#!/usr/bin/env python3
"""A to-do on GitHub and its card on the board, in one go (npm run issue).

  npm run issue -- list                      # every open to-do, what it is for and its column
  npm run issue -- new "Title" < body.md     # makes it, on the board under To do; prints its number
  npm run issue -- start 288                 # its card to In progress
  npm run issue -- done 288 < done.txt       # adds "What was done" (a line per point), the card to Done, closes it

`done` is for after the merge: it refuses while no commit on main names the issue,
unless `--no-code` says there never was any (a question answered, a thing researched).

The token is read from .env.local here and never printed.
"""
import json
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

REPO = "asbj1521/casy"
PROJECT = "PVT_kwHOD5fAM84BbNZz"
STATUS = "PVTSSF_lAHOD5fAM84BbNZzzhV_jKU"
TODO, IN_PROGRESS, DONE = "f75ad846", "47fc9ee4", "98236657"
HEADING = "## What was done"


def git(*args):
    return subprocess.run(["git", *args], check=True, text=True, capture_output=True).stdout.strip()


ROOT = Path(git("rev-parse", "--show-toplevel"))


def token():
    try:
        lines = (ROOT / ".env.local").read_text().splitlines()
    except OSError:
        lines = []
    for line in lines:
        if line.startswith("GitHub repo token="):
            return line.split("=", 1)[1].strip()
    sys.exit(
        "This action requires a key that isn't in your `.env.local`. You may not have access to this part "
        "of the project. Reach out to the project owner to get the correct credentials."
    )


def call(url, data=None, method=None):
    request = urllib.request.Request(
        "https://api.github.com/" + url,
        json.dumps(data).encode() if data else None,
        {"Authorization": "Bearer " + token(), "User-Agent": "casy"},
        method=method,
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as answer:
            return json.load(answer)
    except urllib.error.HTTPError as e:
        sys.exit(f"issue: GitHub said {e.code} to {url}")


def board(query, **variables):
    answer = call("graphql", {"query": query, "variables": variables})
    if answer.get("errors"):
        sys.exit("issue: the board said " + answer["errors"][0]["message"])
    return answer["data"]


def move(issue, status):
    """The issue's card under a status; put on the board first when it isn't there."""
    added = board(
        "mutation($p: ID!, $c: ID!) { addProjectV2ItemById(input: {projectId: $p, contentId: $c}) { item { id } } }",
        p=PROJECT, c=issue["node_id"],
    )
    board(
        "mutation($p: ID!, $i: ID!, $f: ID!, $s: String!) { updateProjectV2ItemFieldValue(input: {projectId: $p, "
        "itemId: $i, fieldId: $f, value: {singleSelectOptionId: $s}}) { projectV2Item { id } } }",
        p=PROJECT, i=added["addProjectV2ItemById"]["item"]["id"], f=STATUS, s=status,
    )


def typed(what):
    text = "" if sys.stdin.isatty() else sys.stdin.read().strip()
    return text or sys.exit(f"issue: give {what} on stdin")


def list_open():
    query = """query($after: String) { repository(owner: "asbj1521", name: "casy") {
      issues(states: OPEN, first: 100, after: $after, orderBy: {field: CREATED_AT, direction: DESC}) {
        pageInfo { hasNextPage endCursor }
        nodes { number title body projectItems(first: 5) { nodes {
          fieldValueByName(name: "Status") { ... on ProjectV2ItemFieldSingleSelectValue { name } } } } } } } }"""
    after = None
    while True:
        page = board(query, after=after)["repository"]["issues"]
        for issue in page["nodes"]:
            columns = [(card["fieldValueByName"] or {}).get("name") for card in issue["projectItems"]["nodes"]]
            column = next((c for c in columns if c), "not on the board")
            about = " ".join(l for l in (issue["body"] or "").splitlines() if l.strip() and not l.startswith("#"))
            print(f"#{issue['number']} {issue['title']} ({column})\n    {about[:300]}")
        if not page["pageInfo"]["hasNextPage"]:
            return
        after = page["pageInfo"]["endCursor"]


def new(title):
    issue = call(f"repos/{REPO}/issues", {"title": title, "body": typed("the body")})
    move(issue, TODO)
    print(f"issue: made #{issue['number']} {title}")


def start(number):
    issue = call(f"repos/{REPO}/issues/{number}")
    move(issue, IN_PROGRESS)
    print(f"issue: #{number} {issue['title']} is in progress")


def done(number, code=True):
    if code:
        git("fetch", "--quiet", "origin", "main")
        if not git("log", "origin/main", "-1", "--format=%h", f"--grep=#{number}([^0-9]|$)", "-E"):
            sys.exit(f"issue: no commit on main names #{number}; merge first, or say --no-code")
    path = f"repos/{REPO}/issues/{number}"
    issue = call(path)
    body = (issue["body"] or "").rstrip()
    if HEADING not in body:
        points = [line.strip().removeprefix("- ") for line in typed("what was done").splitlines() if line.strip()]
        body += f"\n\n---\n\n{HEADING}\n\n" + "\n".join("- " + p for p in points)
    move(issue, DONE)
    closed = call(path, {"body": body, "state": "closed"}, "PATCH")
    print(f"issue: #{number} {closed['title']} is {closed['state']}")


def main():
    what, *rest = sys.argv[1:] or [""]
    if what == "list" and not rest:
        list_open()
    elif what == "new" and len(rest) == 1:
        new(rest[0])
    elif what == "start" and len(rest) == 1 and rest[0].isdigit():
        start(rest[0])
    elif what == "done" and rest and rest[0].isdigit() and rest[1:] in ([], ["--no-code"]):
        done(rest[0], code=not rest[1:])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
