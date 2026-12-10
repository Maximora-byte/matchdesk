#include "MatchDeskPenInput.h"

#include <assert.h>
#include <math.h>

static void test_report_geometry(void) {
    float x = -1.0f, y = -1.0f;
    assert(MatchDeskPenNormalizePoint(10.0, 75.0, 40.0, 100.0, &x, &y));
    assert(x == 0.25f && y == 0.75f);
    assert(MatchDeskPenNormalizePoint(-10.0, 200.0, 40.0, 100.0, &x, &y));
    assert(x == 0.0f && y == 1.0f);
    assert(!MatchDeskPenNormalizePoint(10.0, 10.0, 0.0, 100.0, &x, &y));
    assert(!MatchDeskPenNormalizePoint(NAN, 10.0, 100.0, 100.0, &x, &y));
}

static void test_pressure_and_angles(void) {
    const double pi = 3.14159265358979323846;
    assert(fabsf(MatchDeskPenPressure(1.0, 4.0, pi / 2.0) - 0.25f) < 0.001f);
    assert(fabsf(MatchDeskPenPressure(1.0, 4.0, pi / 6.0) - 0.5f) < 0.001f);
    assert(MatchDeskPenPressure(4.0, 4.0, 0.001) == 1.0f);
    assert(MatchDeskPenPressure(0.0, 0.0, 0.0) == 0.0f);
    assert(MatchDeskPenPressure(NAN, 4.0, 0.0) == 0.0f);
    assert(MatchDeskPenPressure(1.0, 4.0, 0.0) == 0.0f);
    assert(MatchDeskPenDistance(INFINITY) == 0.0f);
    assert(MatchDeskPenDistance(1.5) == 1.0f);
    assert(MatchDeskPenRotation(0.0) == 270);
    assert(MatchDeskPenRotation(pi / 2.0) == 0);
    assert(MatchDeskPenRotation(NAN) == LI_ROT_UNKNOWN);
    assert(MatchDeskPenTilt(0.0) == 90);
    assert(MatchDeskPenTilt(pi / 2.0) == 0);
    assert(MatchDeskPenTilt(INFINITY) == LI_TILT_UNKNOWN);
}

static void test_contact_and_hover_release(void) {
    MatchDeskPenState state = {0};
    assert(!MatchDeskPenMaySend(state, LI_TOUCH_EVENT_MOVE));
    assert(MatchDeskPenMaySend(state, LI_TOUCH_EVENT_HOVER));
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_HOVER, 0.4f, 0.5f);
    assert(MatchDeskPenRequestRelease(&state) == LI_TOUCH_EVENT_HOVER_LEAVE);
    assert(!MatchDeskPenMaySend(state, LI_TOUCH_EVENT_HOVER));
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_HOVER_LEAVE, state.x, state.y);
    assert(MatchDeskPenRequestRelease(&state) == MatchDeskPenNoRelease);

    assert(MatchDeskPenMaySend(state, LI_TOUCH_EVENT_DOWN));
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_DOWN, 0.5f, 0.6f);
    assert(!MatchDeskPenMaySend(state, LI_TOUCH_EVENT_HOVER_LEAVE));
    assert(MatchDeskPenMaySend(state, LI_TOUCH_EVENT_MOVE));
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_MOVE, 0.6f, 0.7f);
    assert(MatchDeskPenRequestRelease(&state) == LI_TOUCH_EVENT_CANCEL_ALL);
    assert(state.x == 0.6f && state.y == 0.7f);
    assert(!MatchDeskPenMaySend(state, LI_TOUCH_EVENT_DOWN));
    assert(MatchDeskPenRequestRelease(&state) == LI_TOUCH_EVENT_CANCEL_ALL);
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_CANCEL_ALL, state.x, state.y);
    assert(!MatchDeskPenMaySend(state, LI_TOUCH_EVENT_MOVE));
    assert(!MatchDeskPenMaySend(state, LI_TOUCH_EVENT_UP));
    assert(MatchDeskPenMaySend(state, LI_TOUCH_EVENT_DOWN));
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_DOWN, 0.2f, 0.3f);
    assert(MatchDeskPenMaySend(state, LI_TOUCH_EVENT_UP));
    MatchDeskPenQueued(&state, LI_TOUCH_EVENT_UP, 0.2f, 0.3f);
    assert(MatchDeskPenRequestRelease(&state) == MatchDeskPenNoRelease);
    assert(MatchDeskPenMaySend(state, LI_TOUCH_EVENT_HOVER));
}

static void test_pencil_click_uses_mouse_with_optional_native_pen(void) {
    const uint32_t pen_advertised = LI_FF_PEN_TOUCH_EVENTS;
    assert(MatchDeskPencilUsesPointer(true, false, false, pen_advertised));
    assert(MatchDeskPencilUsesPointer(true, false, false, 0));
    assert(MatchDeskPencilUsesPointer(true, true, false, 0));
    assert(MatchDeskPencilUsesPointer(true, true, true, pen_advertised));
    assert(!MatchDeskPencilUsesPointer(true, true, false, pen_advertised));
    assert(!MatchDeskPencilUsesPointer(false, false, false, pen_advertised));

    assert(MatchDeskPencilPointerActionForEvent(false, LI_TOUCH_EVENT_DOWN) == MatchDeskPencilPointerPress);
    assert(MatchDeskPencilPointerActionForEvent(true, LI_TOUCH_EVENT_MOVE) == MatchDeskPencilPointerMove);
    assert(MatchDeskPencilPointerActionForEvent(true, LI_TOUCH_EVENT_UP) == MatchDeskPencilPointerRelease);
    assert(MatchDeskPencilPointerActionForEvent(true, LI_TOUCH_EVENT_CANCEL) == MatchDeskPencilPointerCancel);
    assert(MatchDeskPencilPointerActionForEvent(false, LI_TOUCH_EVENT_UP) == MatchDeskPencilPointerIgnore);
}

int main(void) {
    test_report_geometry();
    test_pressure_and_angles();
    test_contact_and_hover_release();
    test_pencil_click_uses_mouse_with_optional_native_pen();
    return 0;
}
