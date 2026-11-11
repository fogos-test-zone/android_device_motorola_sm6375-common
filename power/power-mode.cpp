/*
 * Copyright (C) 2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#include <aidl/android/hardware/power/Mode.h>
#include <hardware/power.h>

#include "Laminar.h"
#include "power-common.h"

using ::aidl::android::hardware::power::Mode;

bool isDeviceSpecificModeSupported(Mode type, bool* _aidl_return) {
    switch (type) {
        case Mode::LAUNCH:
            *_aidl_return = true;
            return true;
        default:
            return false;
    }
}

bool setDeviceSpecificMode(Mode type, bool enabled) {
    switch (type) {
        case Mode::LAUNCH:
            if (enabled) {
                LaminarController::interaction(1500);
                power_hint(POWER_HINT_LAUNCH, NULL);
            }
            return true;
        default:
            return false;
    }
}
