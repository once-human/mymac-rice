#pragma once
#include <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>

/// axis: 1 sideways, 2 up and down. phase: 1 began, 2 changed, 4 ended, 8 cancelled. progress: 1 is one whole desktop.
bool dock_swipe(int axis, int phase, double progress, double velocity);

/// A copy of a finished swipe that ended at this speed, or NULL if it has no trackpad data. Release it.
CGEventRef _Nullable dock_swipe_with_speed(CGEventRef _Nonnull event, int axis, double velocity) CF_RETURNS_RETAINED;
