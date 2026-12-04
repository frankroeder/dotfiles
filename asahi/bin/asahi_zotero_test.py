#!/usr/bin/env python3
"""asahi-zotero: search against a tiny scratch zotero.sqlite built here (never the real library)."""
import json
import os
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "asahi-zotero"
FAILED = 0


def eq(got, expected, msg):
  global FAILED
  if got == expected:
    print(f"ok   {msg}")
  else:
    FAILED += 1
    print(f"FAIL  {msg} got={got!r} expected={expected!r}", file=sys.stderr)


SCHEMA = """
CREATE TABLE libraries (libraryID INTEGER PRIMARY KEY, type TEXT);
CREATE TABLE groups (groupID INTEGER PRIMARY KEY, libraryID INT, name TEXT);
CREATE TABLE itemTypes (itemTypeID INTEGER PRIMARY KEY, typeName TEXT);
CREATE TABLE items (itemID INTEGER PRIMARY KEY, itemTypeID INT, libraryID INT, key TEXT, dateAdded TEXT);
CREATE TABLE deletedItems (itemID INTEGER PRIMARY KEY);
CREATE TABLE fields (fieldID INTEGER PRIMARY KEY, fieldName TEXT);
CREATE TABLE itemDataValues (valueID INTEGER PRIMARY KEY, value);
CREATE TABLE itemData (itemID INT, fieldID INT, valueID INT);
CREATE TABLE creators (creatorID INTEGER PRIMARY KEY, firstName TEXT, lastName TEXT);
CREATE TABLE itemCreators (itemID INT, creatorID INT, creatorTypeID INT, orderIndex INT);
CREATE TABLE itemAttachments (itemID INTEGER PRIMARY KEY, parentItemID INT, linkMode INT, contentType TEXT, path TEXT);
CREATE TABLE tags (tagID INTEGER PRIMARY KEY, name TEXT);
CREATE TABLE itemTags (itemID INT, tagID INT, type INT);
INSERT INTO tags VALUES (1, 'rl'), (2, 'atari'), (3, 'Computer Science - Machine Learning');
INSERT INTO itemTags VALUES (1, 1, 0), (1, 2, 0), (1, 3, 1);
INSERT INTO libraries VALUES (1, 'user'), (2, 'group'), (3, 'feed');
INSERT INTO groups VALUES (777, 2, 'Lab');
INSERT INTO itemTypes VALUES (1, 'journalArticle'), (2, 'preprint'), (3, 'attachment'), (4, 'note'), (5, 'book');
INSERT INTO fields VALUES (1, 'title'), (6, 'date'), (9, 'citationKey'), (8, 'DOI'), (10, 'url'), (2, 'abstractNote'), (12, 'publicationTitle'),
  (13, 'repository'), (14, 'bookTitle');
INSERT INTO creators VALUES (1, 'Volodymyr', 'Mnih'), (2, 'Koray', 'Kavukcuoglu'), (3, 'David', 'Silver'), (4, 'John', 'Schulman'),
  (5, 'Filip', 'Wolski');
"""
# itemID: type, library, key, {field: value}, creators
ITEMS = [
  (1, 1, 1, "DQNKEY01", {"title": "Human-level control through deep reinforcement learning", "date": "2015-02-00 2015-02",
                         "citationKey": "mnih2015human", "DOI": "10.1038/nature14236", "publicationTitle": "Nature",
                         "abstractNote": "An agent that learns\n  from pixels.", "bookTitle": "not the venue"}, [1, 2, 3]),
  (2, 2, 1, "PPOKEY01", {"title": "Proximal Policy Optimization Algorithms", "date": "2017-07-20 2017-07-20",
                         "citationKey": "schulman2017proximal", "url": "http://arxiv.org/abs/1707.06347", "repository": "arXiv"}, [4, 5]),
  (3, 1, 2, "GRPKEY01", {"title": "Asynchronous methods for deep reinforcement learning", "date": "2016"}, [1]),
  (4, 1, 1, "TRASHED1", {"title": "Mnih in the trash", "date": "2014"}, [1]),
  (5, 1, 3, "FEEDITEM", {"title": "Mnih in a feed", "date": "2014"}, [1]),
  (6, 3, 1, "ATTPDF01", {"title": "Full Text PDF"}, []),
  (7, 3, 1, "ATTPDF02", {"title": "Missing PDF"}, []),
  (8, 4, 1, "NOTE0001", {"title": "mnih note"}, []),
  (9, 5, 1, "BOOK0001", {"title": "Reinforcement Learning: An Introduction", "date": "0000-00-00 n.d."}, []),
  (10, 1, 1, "NEWKEY01", {"title": "Deep learning meets reinforcement", "date": "2020"}, [3, 1]),
]


def build(root):
  db = sqlite3.connect(root / "zotero.sqlite")
  db.executescript(SCHEMA)
  fid = {n: i for i, n in db.execute("SELECT fieldID, fieldName FROM fields")}
  for iid, typ, lib, key, data, creators in ITEMS:
    db.execute("INSERT INTO items VALUES (?, ?, ?, ?, ?)", (iid, typ, lib, key, f"2026-11-{iid:02d} 10:00:00"))
    for name, value in data.items():
      vid = db.execute("INSERT INTO itemDataValues (value) VALUES (?)", (value,)).lastrowid
      db.execute("INSERT INTO itemData VALUES (?, ?, ?)", (iid, fid[name], vid))
    for order, cid in enumerate(creators):
      db.execute("INSERT INTO itemCreators VALUES (?, ?, 10, ?)", (iid, cid, order))
  db.execute("INSERT INTO deletedItems VALUES (4)")
  # PPO: a missing PDF first (skipped), then one on disk; DQN: no PDF at all.
  db.execute("INSERT INTO itemAttachments VALUES (7, 2, 0, 'application/pdf', 'storage:gone.pdf')")
  db.execute("INSERT INTO itemAttachments VALUES (6, 2, 1, 'application/pdf', 'storage:Schulman - PPO.pdf')")
  db.commit()
  db.close()
  (root / "storage/ATTPDF01").mkdir(parents=True)
  (root / "storage/ATTPDF01/Schulman - PPO.pdf").write_bytes(b"%PDF-1.4\n")


def search(root, *args, cmd="search"):
  out = subprocess.run([sys.executable, "-I", str(SCRIPT), cmd, *args], env=dict(os.environ, ASAHI_ZOTERO_DIR=str(root)),
                       capture_output=True, text=True, check=True).stdout
  return json.loads(out)


with tempfile.TemporaryDirectory(prefix="asahi-zotero-test-") as tmp:
  root = Path(tmp)
  build(root)

  rows = search(root, "mnih")
  eq([r["key"] for r in rows], ["GRPKEY01", "DQNKEY01", "NEWKEY01"], "creator match (first author first), trash / feed / notes out")
  dqn = rows[1]
  eq(dqn["creators"], "Mnih et al.", "three authors → et al.")
  eq((dqn["year"], dqn["citekey"], dqn["type"], dqn["pdf"]), ("2015", "mnih2015human", "journalArticle", ""), "fields, no PDF")
  eq(dqn["select"], "zotero://select/library/items/DQNKEY01", "user library select URI")
  eq(rows[0]["select"], "zotero://select/groups/777/items/GRPKEY01", "group library select URI")
  eq(rows[0]["creators"], "Mnih", "single author")
  eq((dqn["authors"], dqn["venue"], dqn["abstract"], dqn["doi"]),
     ("Volodymyr Mnih, Koray Kavukcuoglu, David Silver", "Nature", "An agent that learns from pixels.", "10.1038/nature14236"),
     "side card: full names, venue (journal before book title), abstract on one line, DOI")
  eq(dqn["tags"], ["atari", "rl"], "own tags only, sorted (the importer's automatic tag stays out)")
  eq((rows[0]["venue"], rows[0]["abstract"], rows[0]["tags"]), ("", "", []), "no details set → empty")

  ppo = search(root, "PROXIMAL", "schulman")
  eq(len(ppo), 1, "all words, case-insensitive")
  eq(ppo[0]["creators"], "Schulman & Wolski", "two authors")
  eq((ppo[0]["venue"], ppo[0]["url"]), ("arXiv", "http://arxiv.org/abs/1707.06347"), "preprint: the repository is the venue")
  eq(ppo[0]["pdf"], str(root / "storage/ATTPDF01/Schulman - PPO.pdf"), "first PDF that exists (storage: → storage/<key>/)")

  eq([r["key"] for r in search(root, "2015")], ["DQNKEY01"], "year")
  eq([r["key"] for r in search(root, "schulman2017")], ["PPOKEY01"], "citekey")
  eq([r["key"] for r in search(root, "1707.06347")], ["PPOKEY01"], "arXiv id in the URL")
  eq([r["key"] for r in search(root, "nature14236")], ["DQNKEY01"], "DOI")
  eq([r["key"] for r in search(root, "deep", "reinforcement", "learning")], ["GRPKEY01", "DQNKEY01", "NEWKEY01"], "title phrase first, then newest")
  eq(search(root, "introduction")[0]["year"], "", "n.d. date → no year")
  eq(search(root, "nothing-like-this"), [], "no hit → []")
  eq(len(search(root, "deep", "--limit", "1")), 1, "--limit")
  eq(len(search(root, "learning")), 4, "trashed / feed items stay out")
  eq([r["key"] for r in search(root, cmd="recent")], ["NEWKEY01", "BOOK0001", "GRPKEY01", "PPOKEY01", "DQNKEY01"],
     "recent: newest added first, trash / feed / notes / attachments out")
  eq(len(search(root, "--limit", "2", cmd="recent")), 2, "recent --limit")

sys.exit(1 if FAILED else 0)
