# ARCIIMAGE fight dataset

Human fight recordings used for the `mirror` benchmarks. **Empty until contributors send exports.**

## How to contribute
1. Play a few fights at the game link.
2. On the title screen, tick the consent box and press **Export recordings**.
3. Send the `.arcx` file to the maintainer. Say which handle you want credited, or "anonymous".

## What a recording contains
For each decision: a 60-number game-state vector (distances, fighter states, HP, last actions), the action chosen, and a coarse context id. **There are no names, no device info and no timestamps.** Format: see `Session::export_recordings` in `crates/sim/src/session.rs`.

## Consent and license
Every file here was exported with the in-game consent box ticked ("These recordings may be published in the ARCIIMAGE dataset"). The data is licensed **CC BY 4.0**.

## Contributors
_(none yet)_
