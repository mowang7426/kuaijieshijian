#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#include <stdio.h>
static void Dump(Class cls) {
    printf("CLASS %s superclass=%s\n",class_getName(cls),class_getName(class_getSuperclass(cls)));
    unsigned count=0; Method *methods=class_copyMethodList(cls,&count);
    for (unsigned i=0;i<count;i++) {
        NSString *name=NSStringFromSelector(method_getName(methods[i]));
        if (![NSStringFromClass(cls) isEqualToString:@"UIWindow"] || [name rangeOfString:@"system" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"context" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"event" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"secure" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"hit" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"scene" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"size" options:NSCaseInsensitiveSearch].location!=NSNotFound || [name rangeOfString:@"key" options:NSCaseInsensitiveSearch].location!=NSNotFound) printf(" - %s %s\n",sel_getName(method_getName(methods[i])),method_getTypeEncoding(methods[i]));
    }
    free(methods);
    methods=class_copyMethodList(object_getClass(cls),&count);
    for (unsigned i=0;i<count;i++) printf(" + %s %s\n",sel_getName(method_getName(methods[i])),method_getTypeEncoding(methods[i]));
    free(methods);
}
int main(void) { @autoreleasepool {
    dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",RTLD_LAZY);
    for (NSString *name in @[@"SBSAccessibilityWindowHostingController",@"SBSAccessibilityWindowHostingSpecification",@"CAContext",@"CALayer",@"UIWindow"]) { Class cls=NSClassFromString(name); if (cls) Dump(cls); else printf("missing %s\n",name.UTF8String); }
} return 0; }
