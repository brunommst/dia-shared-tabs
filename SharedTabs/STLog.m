#import "StdPatch/StdPatch.h"
#import "STLog.h"

void STLog(NSString *format, ...) {
    if (![DPSettingsDefaults() boolForKey:@"sharedTabsDebug"]) return;
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/Claude/Projects/Dia Tweak/logs"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [folder stringByAppendingPathComponent:@"shared-tabs.log"];
    NSData *data = [[NSString stringWithFormat:@"%@ %@\n", [NSDate date], line] dataUsingEncoding:NSUTF8StringEncoding];
    NSFileHandle *file = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!file) {
        [data writeToFile:path atomically:NO];
        return;
    }
    [file seekToEndOfFile];
    [file writeData:data];
    [file closeFile];
}
