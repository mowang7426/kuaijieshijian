#pragma once
#import <Foundation/Foundation.h>
#import <os/log.h>
#ifndef APELIN_PACKAGE_ID
#define APELIN_PACKAGE_ID "com.mowang.quicktimefestival"
#endif
#ifndef APELIN_BUILD_ID
#define APELIN_BUILD_ID "local-test"
#endif
#define QT_DOMAIN @APELIN_PACKAGE_ID
#define QT_CHANGED APELIN_PACKAGE_ID "/changed"
static inline os_log_t QTLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log=os_log_create(APELIN_PACKAGE_ID, "capsule"); });
    return log;
}
