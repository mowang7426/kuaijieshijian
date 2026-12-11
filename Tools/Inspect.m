#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <mach-o/loader.h>
#import <mach-o/fat.h>
#import <libkern/OSByteOrder.h>
#import <stdio.h>

int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc<3) { fprintf(stderr,"usage: inspect plist|strings|classes path\n"); return 2; }
        NSString *mode=@(argv[1]);
        if ([mode isEqual:@"classes"]) {
            [[NSBundle bundleWithPath:@"/System/Library/Frameworks/UIKit.framework"] load];
            for (int i=2;i<argc;i++) {
                Class cls=objc_getClass(argv[i]); printf("CLASS %s : %s\n",argv[i],cls ? class_getName(class_getSuperclass(cls)) : "<missing>");
                unsigned int n=0; Method *methods=class_copyMethodList(cls,&n);
                for (unsigned j=0;j<n;j++) printf("  %s %s\n",sel_getName(method_getName(methods[j])),method_getTypeEncoding(methods[j]));
                free(methods);
                Ivar *ivars=class_copyIvarList(cls,&n);
                for (unsigned j=0;j<n;j++) printf("  ivar %s %s\n",ivar_getName(ivars[j]),ivar_getTypeEncoding(ivars[j]));
                free(ivars);
            }
            return 0;
        }
        NSData *data=[NSData dataWithContentsOfFile:@(argv[2])]; if (!data) return 3;
        if ([mode isEqual:@"plist"]) {
            NSError *error=nil;
            id plist=[NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:&error];
            if (!plist) return 4;
            NSData *xml=[NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:&error];
            fwrite(xml.bytes,1,xml.length,stdout); return 0;
        }
        if (![mode isEqual:@"strings"]) return 2;
        const uint8_t *bytes=data.bytes;
        for (NSUInteger i=0;i<data.length;) {
            NSUInteger start=i; while (i<data.length && bytes[i]!=0) i++;
            if (i>start+3 && i-start<300) {
                NSString *text=[[NSString alloc] initWithBytes:bytes+start length:i-start encoding:NSUTF8StringEncoding];
                if (text && [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound) printf("%s\n",text.UTF8String);
            }
            i++;
        }
    }
    return 0;
}
