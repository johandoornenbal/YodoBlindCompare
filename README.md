# YODO Blind Compare

Compare two complete FX chains on one REAPER track. Save different plugins,
plugin orders, or settings to **A** and **B**, learn their loudness separately,
and audition them as **1** and **2** without seeing the assignment.

The interface is a native REAPER Lua action with a small JSFX at the end of the
track. The action captures and recalls the chain. The JSFX measures
loudness before its gain stage and applies the learned attenuation. Both use
REAPER's built-in tools.

## Install on your Mac

Requires REAPER 7. Supports mono, stereo, and multichannel track FX, including the Master track. Open REAPER at least once
so it creates its resource folder, then close it and run:

```bash
git clone https://github.com/johandoornenbal/YodoBlindCompare.git
cd YodoBlindCompare
bash scripts/install-mac.sh
```

Open REAPER and choose **Actions → Show action list → New action → Load ReaScript**.
Load the **YODO Blind Compare.lua** file printed by the installer, then run
**YODO Blind Compare** from the Action List. You can assign it a keyboard shortcut
or add it to a toolbar.

For a portable or custom installation, use **Options → Show REAPER resource
path in explorer/finder**, then pass that path to the script:

```bash
bash scripts/install-mac.sh --resource-path "/path/to/REAPER"
```

The installer copies the action and its Lua module into
`Scripts/YODO/BlindCompare` and the meter into `Effects/YODO`. It can also
install into a Linux REAPER resource folder. No compile, code signing, or
additional REAPER extension is required.

## Save and compare

1. Open the action. If exactly one supported track is selected, the
   action pins it automatically. Use the **Choose Track...** dropdown to pick another
   track, including **Master**, or to choose a target when REAPER has several tracks
   selected. The panel shows the pinned track below the header. Subsequent
   REAPER selections leave the comparison on the pinned track.
2. Set up your first FX chain and click **Save A**. Change plugins, order or
   settings, then click **Save B**. Clicking **A** or **B** recalls its saved chain.
   Each **Save** replaces the corresponding slot and clears that slot's old
   loudness measurement.
3. Learn both slots if you want to compare at matched loudness. Click
   **Blind Compare** to start with a new random assignment of A and B to **1**
   and **2**. The assignment stays fixed while you switch. **Reveal** restores
   the panel and highlights the playing slot.
4. Save the REAPER project to keep the snapshots, measurements, and match
   toggle. Reopen the action and pin the same track to use them again.

Each snapshot uses REAPER's saved **normal track FX chain** state, including
plugin order, settings, per-FX wet/dry, and bypass states. The rest of the track
chunk is kept from the live track, including its items, fader, sends and input
FX. Master A/B slots are independent of regular tracks and affect the Master FX chain. Monitoring FX stay outside the comparison. The action calls REAPER to hide the target's chain and floating FX windows
during blind switches. Other REAPER views can still expose what changed. Chains
with different plugins may briefly reload or interrupt tails. Plugins must
be installed and able to restore their saved state on the machine doing the
comparison. Automatable FX parameters and envelopes in the saved chain may
replay during audition.

## Learn loudness matching

Use the **same representative passage** for both measurements. A passage of
about 8–15 seconds is a good starting point. For repeatable measurements,
mark a time selection, switch Repeat off, and start playback from the same
point each time.

1. With playback stopped, click **Learn A**. This recalls saved A and arms
   the meter. Start playback from your chosen position.
2. Stop at the end of the passage and click **Finish Learning**. The panel
   shows A's integrated LUFS. The meter also finishes automatically after
   collecting 15 seconds of qualifying windows. Use at least 3.3 seconds
   of continuous audible audio so there are enough 400 ms windows.
3. Click **Learn B**, return to the same start position and repeat. Keep the
   source and playback passage the same. Avoid editing the track FX while
   learning, since the measurement is stored against the saved slot.
4. Leave **LUFS Match ON** for a level-matched comparison. The quieter slot
   stays at unity and the louder slot is attenuated to its measured loudness.
   The panel shows each adjustment in dB. A slot at **−4.0 dB** plays 4 dB
   lower than its uncorrected chain. **LUFS Match OFF** gives both slots unity
   gain while keeping the measurements.

The meter uses BS.1770 K-weighting, 400 ms windows at 100 ms hops,
and absolute and relative loudness gates. Silence below the absolute gate
doesn't advance the qualifying window count. The meter uses channel 1 on a
true mono track and channels 1–2 on stereo and multichannel tracks. It applies
the match gain to those same channels. The track's channel count and other FX
pin mappings are preserved. Channels 3 and above remain available for
sidechains and auxiliary signals. Measurement is after the FX and
before the match gain, track fader and pan. It is local to the selected track.
Matching waits for both measurements and attenuates by at most 24 dB. The
panel flags differences beyond that range. The result is a fixed gain for
the measured passage. Remeasure after changing the source or saving a new
chain. **Cancel** or an unsuccessful measurement retains the previous
successful result.

The **YODO Blind Compare Meter** stays at the end of the FX chain and retains
the active gain if you close the action. Use **LUFS Match OFF** to return it
to unity. If you stop using the tool on that track, you can remove the JSFX
from the live chain. Recalling a saved slot restores the companion.

## Development checks

Run the Lua tests with `lua tests/check.lua` or `texlua tests/check.lua`. They
cover FX chunk isolation, project storage, loudness gating, and the action's
save, learn, recall and blind workflow through a mocked REAPER API.

For compiled JSFX validation with [ysfx](https://github.com/jpcima/ysfx), run
`bash tests/check-jsfx.sh /path/to/ysfx/source /path/to/ysfx/build` on Linux.
It checks the pre-gain meter on mono and stereo 1 kHz tones and verifies the applied
output gain. The installer can be tested using a temporary resource directory
with a space in its name.

The live REAPER integration, including opaque plugin state recall, is best
checked with two audibly different chains and the **Learn A / Learn B**
procedure above. Compare after reopening the project to verify the exact
plugins and settings you use.
