#pragma once
#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>

/// Marks swipes made here, so they are not mistaken for the trackpad's.
enum { DOCK_SWIPE_OURS = 0x52494345 };

/// axis: 1 sideways, 2 up and down. phase: 1 began, 2 changed, 4 ended, 8 cancelled. progress: 1 is one whole desktop.
bool dock_swipe(int axis, int phase, double progress, double velocity);

/// How fast a finished swipe was going, as the trackpad wrote it. 0 if there is no trackpad data.
double dock_swipe_speed(CGEventRef _Nonnull event);

/// A copy of a finished swipe that ended at this speed, the same way it was going. NULL if there is no trackpad data.
CGEventRef _Nullable dock_swipe_with_speed(CGEventRef _Nonnull event, double speed) CF_RETURNS_RETAINED;
