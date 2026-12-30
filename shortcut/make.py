#!/usr/bin/env python3
"""Writes and signs the ready-made "pooping?" shortcut. See README.md beside this."""
import plistlib
import subprocess
import sys
from pathlib import Path

NAME = "pooping?"
# The struct in Poopalz/App/DropIntents.swift. Renaming it breaks every shortcut people have already added.
INTENT = "AskPoopingIntent"
POOPALZ = {"BundleIdentifier": "com.poopalz.app", "Name": "Poopalz", "TeamIdentifier": "743GT2AJ24"}
# Apps people scroll. No messaging, work or health apps. Each id is from the App Store, each team from the company's
# own /.well-known/apple-app-site-association.
APPS = [
    ("Instagram", "com.burbn.instagram", "MH9GU9K5PX"),
    ("TikTok", "com.zhiliaoapp.musically", "MJ797D8U6F"),
    ("YouTube", "com.google.ios.youtube", "EQHXZ8M8AV"),
    ("Reddit", "com.reddit.Reddit", "2TDUX39LX8"),
    ("X", "com.atebits.Tweetie2", "8248RGMF2D"),
    ("Facebook", "com.facebook.Facebook", "T84QZS65DQ"),
    ("Snapchat", "com.toyopagroup.picaboo", "3MY7A92V5W"),
    ("Threads", "com.burbn.barcelona", "MH9GU9K5PX"),
]
TRIGGER = "5B7C1E0A-3F0B-4B0E-9C57-0D6C2A1F4E35"
ACTION = "0E6B6C52-7D0E-4C0B-8E52-5F1B9B0A7C11"

shortcut = {
    "WFWorkflowActions": [{
        "WFWorkflowActionIdentifier": f"{POOPALZ['BundleIdentifier']}.{INTENT}",
        "WFWorkflowActionParameters": {"AppIntentDescriptor": {"AppIntentIdentifier": INTENT, **POOPALZ}, "UUID": ACTION},
    }],
    "WFWorkflowTriggers": [{
        "WFTriggerIdentifier": "WFAppInFocusTrigger",
        "WFTriggerSerializedParameters": {"WFSelectedApps": [
            {"BundleIdentifier": bundle, "Name": name, "TeamIdentifier": team} for name, bundle, team in APPS
        ]},
        "WFTriggerUUID": TRIGGER,
    }],
    # Puts the Automation switch on the Add screen. Give it no default answer: with "on", the switch shows green and
    # the automation is then added switched off (iOS 27.2).
    "WFWorkflowImportQuestions": [{
        "Category": "Trigger", "ParameterKey": "__enabled__", "Text": "Turn this on so Poopalz can ask", "TriggerUUID": TRIGGER,
    }],
    "WFWorkflowIcon": {"WFWorkflowIconGlyphNumber": 59511, "WFWorkflowIconStartColor": 4251333119},
    "WFWorkflowClientVersion": "2610",
    "WFWorkflowMinimumClientVersion": 900,
    "WFWorkflowMinimumClientVersionString": "900",
    "WFWorkflowHasShortcutInputVariables": False,
    "WFWorkflowInputContentItemClasses": [],
    "WFWorkflowOutputContentItemClasses": [],
    "WFWorkflowTypes": [],
    "WFQuickActionSurfaces": [],
}

out = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
out.mkdir(parents=True, exist_ok=True)
unsigned = out / "unsigned.shortcut"
signed = out / f"{NAME}.shortcut"
unsigned.write_bytes(plistlib.dumps(shortcut, fmt=plistlib.FMT_BINARY))
try:
    subprocess.run(["shortcuts", "sign", "--mode", "anyone", "--input", unsigned, "--output", signed], check=True)
finally:
    unsigned.unlink()
print(signed)
