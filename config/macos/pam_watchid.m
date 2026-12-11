// macOS PAM module enabling Apple Watch (and Touch ID) for sudo.
// Uses LAPolicyDeviceOwnerAuthenticationWithBiometricsOrCompanion so Touch ID
// and Apple Watch prompts work together, including in clamshell mode or on
// external keyboards. Install to /usr/local/lib/pam/pam_watchid.so via
// `mise run sudo-watchid`.
#include <dispatch/dispatch.h>
#include <security/pam_appl.h>
#include <security/pam_modules.h>
#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>

PAM_EXTERN int pam_sm_authenticate(pam_handle_t *pamh, int flags, int argc, const char **argv) {
    (void)pamh;
    (void)flags;
    (void)argc;
    (void)argv;

    @autoreleasepool {
        LAContext *context = [[LAContext alloc] init];
        if (!context) {
            return PAM_IGNORE;
        }

        LAPolicy policy;
        if (@available(macOS 15.0, *)) {
            policy = LAPolicyDeviceOwnerAuthenticationWithBiometricsOrCompanion;
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            policy = LAPolicyDeviceOwnerAuthenticationWithBiometricsOrWatch;
#pragma clang diagnostic pop
        }

        NSError *error = nil;
        if (![context canEvaluatePolicy:policy error:&error]) {
            return PAM_IGNORE;
        }

        __block BOOL authenticated = NO;
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        [context evaluatePolicy:policy
                localizedReason:@"authenticate for sudo"
                          reply:^(BOOL success, NSError *evalError) {
                              (void)evalError;
                              authenticated = success;
                              dispatch_semaphore_signal(sem);
                          }];
        dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
        return authenticated ? PAM_SUCCESS : PAM_IGNORE;
    }
}

PAM_EXTERN int pam_sm_setcred(pam_handle_t *pamh, int flags, int argc, const char **argv) {
    (void)pamh;
    (void)flags;
    (void)argc;
    (void)argv;
    return PAM_SUCCESS;
}
