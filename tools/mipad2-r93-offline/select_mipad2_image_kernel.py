#!/usr/bin/env python3
"""Resolve only tested source identities for manual Mi Pad 2 image previews."""
import argparse
import json


PROFILES = {
    "r93": {
        "revision": "93",
        "source_ref": "8a939526ede2b897f152d8d5265b84d79d741cff",
        "source_commit": "8a939526ede2b897f152d8d5265b84d79d741cff",
        "artifact_suffix": "-r93",
    },
}
TRIAL_PROFILES = tuple(profile for profile in PROFILES if profile != "r32")


def select_trial(profile):
    if profile not in TRIAL_PROFILES:
        raise ValueError("expected an isolated kernel trial profile")
    return select(profile)


def select(profile, requested_commit="", reuse_r32=False):
    if profile not in PROFILES:
        raise ValueError("unknown Mi Pad 2 image kernel profile")
    pin = PROFILES[profile]
    if requested_commit and requested_commit != pin["source_commit"]:
        raise ValueError(f"kernel_commit does not match the exact source for {profile}")
    if reuse_r32 and profile != "r32":
        raise ValueError("the retained package can only be reused with r32")
    return {
        **pin,
        "profile": profile,
        "kernelrelease": f"7.2.15-mipad2-integrated-r{pin['revision']}",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", required=True, choices=PROFILES)
    parser.add_argument("--commit", default="")
    parser.add_argument("--reuse-r32", choices=("false", "true"), default="false")
    parser.add_argument("--field", choices=("kernelrelease",))
    args = parser.parse_args()
    try:
        result = select(args.profile, args.commit, args.reuse_r32 == "true")
    except ValueError as exc:
        parser.error(str(exc))
    print(result[args.field] if args.field else json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
