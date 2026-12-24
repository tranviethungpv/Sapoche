// Nothing in the app may come, go or change in one frame of a motion (`docs/ops/ui-standard.md` "Chuyển động"): every
// change that is filmed for a look at it is gone through frame by frame here, a share of them in each of these files.
import '../shots/motion_frames_test.dart';

void main() => film(part: 1, parts: 4, pops: true);
