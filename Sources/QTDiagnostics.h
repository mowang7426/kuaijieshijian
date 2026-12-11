#pragma once
#import <Foundation/Foundation.h>
#define QT_DIAGNOSTIC_REQUEST "com.mowang.quicktimefestival/diagnostic-request"
FOUNDATION_EXPORT void QTStartDiagnosticListener(NSDictionary *(^provider)(void));
FOUNDATION_EXPORT NSString *QTRequestDiagnosticReport(void);
FOUNDATION_EXPORT NSDictionary *QTReadDiagnosticReport(void);
FOUNDATION_EXPORT NSString *QTDiagnosticReportText(NSDictionary *report);
