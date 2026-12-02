#!/usr/bin/env python3
"""Resolve only tested source identities for manual Mi Pad 2 image previews."""
import argparse
import json


PROFILES = {
    "r32": {
        "revision": "32",
        "source_ref": "codex/mipad2-72-hardware-qualification",
        "source_commit": "603f99209cba3fc41e697890f980f68873f94c52",
        "qualification_runs": [],
        "artifact_suffix": "",
    },
    "r33": {
        "revision": "33",
        "source_ref": "mipad2-7.2.15-consolidated-20261202",
        "source_commit": "d7734a959ba853ddec3e05ec93af04c2383c9a87",
        "qualification_runs": ["46634490786", "46755246015"],
        "artifact_suffix": "-r33",
    },
    "r34": {
        "revision": "34",
        "source_ref": "mipad2-7.2.15-rt5659-acpi-guard-20261202",
        "source_commit": "8783d797fa7c0632bf23118f5c3fa096efa9a3ae",
        "qualification_runs": ["46846158556", "46850975620"],
        "artifact_suffix": "-r34",
    },
    "r35": {
        "revision": "35",
        "source_ref": "mipad2-7.2.15-ov5693-first-probe-20261202",
        "source_commit": "9f3d1fd3ed4eb671dbb881d597127a80ff940613",
        "qualification_runs": ["46876104971", "46882305201"],
        "artifact_suffix": "-r35",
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
