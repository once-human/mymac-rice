// Posts one step of a sideways Dock swipe, the way the trackpad does on macOS 27.
// The event format comes from InstantSpaceSwitcher by jurplel, by way of interspace by cnrad. See THIRD-PARTY.md.
#include "include/DockSwipe.h"
#include <ApplicationServices/ApplicationServices.h>
#include <mach/mach_time.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

static const CGEventField kCGSEventTypeField = (CGEventField)55;
static const CGEventField kCGEventGestureHIDType = (CGEventField)110;
static const CGEventField kCGEventGestureSwipeMask = (CGEventField)115;
static const CGEventField kCGEventGestureSwipeMotion = (CGEventField)123;
static const CGEventField kCGEventGestureSwipeProgress = (CGEventField)124;
static const CGEventField kCGEventGestureSwipePositionX = (CGEventField)125;
static const CGEventField kCGEventGestureSwipePositionY = (CGEventField)126;
static const CGEventField kCGEventGestureSwipeVelocityX = (CGEventField)129;
static const CGEventField kCGEventGestureSwipeVelocityY = (CGEventField)130;
static const CGEventField kCGEventGesturePhase = (CGEventField)132;
static const CGEventField kCGEventGesturePhaseAlias = (CGEventField)134;
static const CGEventField kCGEventGestureZoomDeltaY = (CGEventField)138;
static const CGEventField kCGEventSourceUnixProcessIDAlias = (CGEventField)169;

static const uint32_t kIOHIDEventTypeDockSwipe = 23;
static const uint32_t kIOHIDEventTypeVelocity = 9;
static const uint32_t kIOHIDEventTypeFluidTouchGesture = 23;
static const uint16_t kIOHIDGestureFlavorDockPrimary = 3;

enum {
    kCGSEventGesture = 29,
    kCGSEventDockControl = 30,
};

enum {
    kCGSGesturePhaseBegan = 1,
    kCGSGesturePhaseChanged = 2,
    kCGSGesturePhaseEnded = 4,
    kCGSGesturePhaseCancelled = 8,
};

static const uint16_t kCGGestureMotionHorizontal = 1;

#pragma pack(push, 1)

typedef struct {
    uint32_t size;
    uint32_t type;
    uint32_t options;
    uint8_t depth;
    uint8_t reserved[3];
} IOHIDEventBase;

typedef struct {
    IOHIDEventBase base;
    int32_t position_x;
    int32_t position_y;
    int32_t position_z;
    uint32_t swipe_mask;
    uint16_t gesture_motion;
    uint16_t gesture_flavor;
    int32_t swipe_progress;
} IOHIDFluidTouchGestureData;

typedef struct {
    IOHIDEventBase base;
    int32_t velocity_x;
    int32_t velocity_y;
    int32_t velocity_z;
} IOHIDVelocityEventData;

typedef struct {
    uint64_t timestamp;
    uint64_t sender_id;
    uint32_t options;
    uint32_t attribute_length;
    uint32_t event_count;
} IOHIDSystemQueueElementHeader;

#pragma pack(pop)

_Static_assert(sizeof(IOHIDEventBase) == 16, "unexpected IOHID event base layout");
_Static_assert(sizeof(IOHIDFluidTouchGestureData) == 40, "unexpected IOHID fluid gesture layout");
_Static_assert(sizeof(IOHIDVelocityEventData) == 28, "unexpected IOHID velocity layout");
_Static_assert(sizeof(IOHIDSystemQueueElementHeader) == 28, "unexpected IOHID queue header layout");

static int32_t to_fixed1616(double value) {
    int32_t fixed = (int32_t)(value * 65536.0);
    if (fixed == 0 && value != 0.0) {
        return value > 0.0 ? 1 : -1;
    }
    return fixed;
}

static uint8_t *make_iohid_payload(CGEventRef event, size_t *outLength) {
    int64_t phase = CGEventGetIntegerValueField(event, kCGEventGesturePhase);
    int64_t motion = CGEventGetIntegerValueField(event, kCGEventGestureSwipeMotion);
    double progress = CGEventGetDoubleValueField(event, kCGEventGestureSwipeProgress);
    double posX = CGEventGetDoubleValueField(event, kCGEventGestureSwipePositionX);
    double posY = CGEventGetDoubleValueField(event, kCGEventGestureSwipePositionY);
    double velX = CGEventGetDoubleValueField(event, kCGEventGestureSwipeVelocityX);
    double velY = CGEventGetDoubleValueField(event, kCGEventGestureSwipeVelocityY);
    int64_t swipeMask = CGEventGetIntegerValueField(event, kCGEventGestureSwipeMask);

    bool includeVelocity = (velX != 0.0 || velY != 0.0 || phase == kCGSGesturePhaseEnded);
    size_t length = sizeof(IOHIDSystemQueueElementHeader) + sizeof(IOHIDFluidTouchGestureData);
    if (includeVelocity) {
        length += sizeof(IOHIDVelocityEventData);
    }

    uint8_t *payload = (uint8_t *)calloc(1, length);
    if (!payload) {
        return NULL;
    }

    IOHIDSystemQueueElementHeader *header = (IOHIDSystemQueueElementHeader *)payload;
    uint64_t timestamp = CGEventGetTimestamp(event);
    header->timestamp = timestamp != 0 ? timestamp : mach_absolute_time();
    header->event_count = includeVelocity ? 2 : 1;

    IOHIDFluidTouchGestureData *fluid =
        (IOHIDFluidTouchGestureData *)(payload + sizeof(IOHIDSystemQueueElementHeader));
    fluid->base.size = sizeof(IOHIDFluidTouchGestureData);
    fluid->base.type = kIOHIDEventTypeFluidTouchGesture;
    fluid->base.options = (uint32_t)((phase & 0xFF) << 24);
    fluid->position_x = to_fixed1616(posX);
    fluid->position_y = to_fixed1616(posY);
    fluid->swipe_mask = (uint32_t)swipeMask;
    fluid->gesture_motion = (uint16_t)motion;
    fluid->gesture_flavor = kIOHIDGestureFlavorDockPrimary;
    fluid->swipe_progress = to_fixed1616(progress);

    if (includeVelocity) {
        IOHIDVelocityEventData *velocity = (IOHIDVelocityEventData *)(
            payload + sizeof(IOHIDSystemQueueElementHeader) + sizeof(IOHIDFluidTouchGestureData));
        velocity->base.size = sizeof(IOHIDVelocityEventData);
        velocity->base.type = kIOHIDEventTypeVelocity;
        velocity->base.depth = 1;
        velocity->velocity_x = to_fixed1616(velX);
        velocity->velocity_y = to_fixed1616(velY);
    }

    *outLength = length;
    return payload;
}

/// Appends the IOHID payload (field 4205) to the serialized event. Returns a retained event.
static CGEventRef augment_event(CGEventRef event) {
    CFDataRef data = CGEventCreateData(kCFAllocatorDefault, event);
    if (!data) {
        return NULL;
    }

    const uint8_t *bytes = CFDataGetBytePtr(data);
    CFIndex length = CFDataGetLength(data);

    // Serialized format version 2 only.
    if (length < 4 || bytes[0] != 0 || bytes[1] != 0 || bytes[2] != 0 || bytes[3] != 2) {
        CFRelease(data);
        return NULL;
    }

    size_t payloadLength = 0;
    uint8_t *payload = make_iohid_payload(event, &payloadLength);
    if (!payload) {
        CFRelease(data);
        return NULL;
    }

    size_t newLength = (size_t)length + 4 + payloadLength;
    uint8_t *newBytes = (uint8_t *)malloc(newLength);
    if (!newBytes) {
        free(payload);
        CFRelease(data);
        return NULL;
    }

    memcpy(newBytes, bytes, (size_t)length);
    // 4-byte tag: payload size, then field ID 4205, both big-endian.
    newBytes[length] = (uint8_t)((payloadLength >> 8) & 0xFF);
    newBytes[length + 1] = (uint8_t)(payloadLength & 0xFF);
    newBytes[length + 2] = (uint8_t)((4205 >> 8) & 0xFF);
    newBytes[length + 3] = (uint8_t)(4205 & 0xFF);
    memcpy(newBytes + length + 4, payload, payloadLength);

    free(payload);
    CFRelease(data);

    CFDataRef newData = CFDataCreate(kCFAllocatorDefault, newBytes, (CFIndex)newLength);
    free(newBytes);
    if (!newData) {
        return NULL;
    }

    CGEventRef result = CGEventCreateFromData(kCFAllocatorDefault, newData);
    CFRelease(newData);
    return result;
}

bool dock_swipe(int axis, int phase, double progress, double velocity) {
    const bool upright = axis == 2;
    CGEventRef ev = CGEventCreate(NULL), companion = CGEventCreate(NULL), whole = NULL;
    if (ev && companion) {
        CGEventSetIntegerValueField(ev, kCGSEventTypeField, kCGSEventDockControl);
        CGEventSetIntegerValueField(ev, kCGEventGestureHIDType, kIOHIDEventTypeDockSwipe);
        CGEventSetIntegerValueField(ev, kCGEventSourceUserData, DOCK_SWIPE_OURS);
        CGEventSetIntegerValueField(ev, kCGEventGesturePhase, phase);
        CGEventSetIntegerValueField(ev, kCGEventGesturePhaseAlias, phase);
        CGEventSetIntegerValueField(ev, kCGEventGestureSwipeMotion, axis);
        CGEventSetDoubleValueField(ev, kCGEventGestureSwipeProgress, progress);
        CGEventSetDoubleValueField(ev, kCGEventGestureZoomDeltaY, 3.0);
        CGEventSetDoubleValueField(ev, kCGEventSourceUnixProcessIDAlias, (double)mach_absolute_time());
        CGEventSetDoubleValueField(ev, upright ? kCGEventGestureSwipePositionY : kCGEventGestureSwipePositionX, 0.1);
        if (phase == kCGSGesturePhaseEnded) { CGEventSetDoubleValueField(ev, kCGEventGestureSwipeVelocityX, velocity); CGEventSetDoubleValueField(ev, kCGEventGestureSwipeVelocityY, velocity); }
        CGEventSetIntegerValueField(companion, kCGSEventTypeField, kCGSEventGesture);
        whole = augment_event(ev);
        if (whole) { CGEventPost(kCGSessionEventTap, whole); CGEventPost(kCGSessionEventTap, companion); }
    }
    bool ok = whole != NULL;
    if (ev) CFRelease(ev);
    if (companion) CFRelease(companion);
    if (whole) CFRelease(whole);
    return ok;
}

/// Finds the speed inside a serialized swipe's trackpad data, or returns 0.
static size_t find_speed(const uint8_t *bytes, size_t length) {
    const size_t head = sizeof(IOHIDSystemQueueElementHeader);
    for (size_t i = 4; i + 4 + head <= length; i++) {
        if (bytes[i + 2] != (4205 >> 8) || bytes[i + 3] != (4205 & 0xFF)) continue;
        size_t size = ((size_t)bytes[i] << 8) | bytes[i + 1], start = i + 4;
        if (size < head + sizeof(IOHIDFluidTouchGestureData) || start + size > length) continue;
        IOHIDSystemQueueElementHeader h; memcpy(&h, bytes + start, head);
        size_t at = start + head + h.attribute_length, end = start + size;
        bool swipe = false;
        for (uint32_t n = 0; n < h.event_count && at + sizeof(IOHIDEventBase) <= end; n++) {
            IOHIDEventBase b; memcpy(&b, bytes + at, sizeof b);
            if (b.size < sizeof b || at + b.size > end) break;
            if (b.type == kIOHIDEventTypeFluidTouchGesture) swipe = true;
            if (b.type == kIOHIDEventTypeVelocity && swipe && b.size >= sizeof(IOHIDVelocityEventData)) return at + offsetof(IOHIDVelocityEventData, velocity_x);
            at += b.size;
        }
    }
    return 0;
}

double dock_swipe_speed(CGEventRef event) {
    CFDataRef data = CGEventCreateData(kCFAllocatorDefault, event);
    if (!data) return 0;
    size_t at = find_speed(CFDataGetBytePtr(data), (size_t)CFDataGetLength(data));
    int32_t v = 0; if (at) memcpy(&v, CFDataGetBytePtr(data) + at, sizeof v);
    CFRelease(data);
    return v / 65536.0;
}

CGEventRef dock_swipe_with_speed(CGEventRef event, double speed) {
    CFDataRef data = CGEventCreateData(kCFAllocatorDefault, event);
    if (!data) return NULL;
    CFMutableDataRef copy = CFDataCreateMutableCopy(kCFAllocatorDefault, 0, data);
    CFRelease(data);
    if (!copy) return NULL;
    uint8_t *bytes = CFDataGetMutableBytePtr(copy);
    size_t at = find_speed(bytes, (size_t)CFDataGetLength(copy));
    CGEventRef out = NULL;
    if (at) {
        // The trackpad writes both directions the same, but this copy can have the opposite sign from the event's own
        // fields. Each keeps its sign. Mixing them up throws the desktop backwards.
        int32_t old; memcpy(&old, bytes + at, sizeof old);
        int32_t v = to_fixed1616(old < 0 ? -speed : speed);
        memcpy(bytes + at, &v, sizeof v); memcpy(bytes + at + sizeof v, &v, sizeof v);
        out = CGEventCreateFromData(kCFAllocatorDefault, copy);
    }
    CFRelease(copy);
    for (int i = 0; out && i < 2; i++) {
        CGEventField f = i ? kCGEventGestureSwipeVelocityY : kCGEventGestureSwipeVelocityX;
        CGEventSetDoubleValueField(out, f, CGEventGetDoubleValueField(event, f) < 0 ? -speed : speed);
    }
    return out;
}
