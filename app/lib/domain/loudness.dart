/// Volume normalisation: how much to turn an episode up or down.
library;

import 'dart:math' as math;

/// The level shows are evened out to, in LUFS of the mono downmix (what the
/// analysis measures). About -16 LUFS for stereo: the usual podcast target.
const targetLufs = -19.0;

/// The most normalisation changes the volume, either way (dB).
const maxGainDb = 12.0;

/// Gain (dB) to bring audio measured at [lufs] to [targetLufs]; 0 when unknown.
double normalizationGain(double? lufs) {
  if (lufs == null || !lufs.isFinite) return 0;
  return (targetLufs - lufs).clamp(-maxGainDb, maxGainDb);
}

/// Splits a gain into the player's volume (cuts, `0..1`) and a boost in dB
/// for a loudness enhancer (Android). Without an enhancer, boosts are dropped.
({double volume, double boostDb}) applyGain(
  double db, {
  required bool canBoost,
}) {
  if (db <= 0) return (volume: math.pow(10, db / 20).toDouble(), boostDb: 0);
  return (volume: 1, boostDb: canBoost ? db : 0);
}
