#import <Cocoa/Cocoa.h>

@interface OrbitDelegate : NSObject <NSApplicationDelegate>
@property(nonatomic, strong) NSStatusItem *item;
@property(nonatomic, strong) NSTask *child;
@property(nonatomic) BOOL stopping;
@property(nonatomic) BOOL restarting;
@end

@implementation OrbitDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    NSImage *icon = [NSImage imageWithSystemSymbolName:@"moon.stars.fill" accessibilityDescription:@"Orbit"];
    icon.template = YES;
    self.item.button.image = icon;
    self.item.button.toolTip = @"ChatGPT + Orbit";
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Orbit"];
    [menu addItemWithTitle:@"Orbit  ·  ⌥⇧O 打开设置" action:nil keyEquivalent:@""];
    [menu addItemWithTitle:@"显示 ChatGPT" action:@selector(showChat:) keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:@"停止主题并退出 Orbit" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    self.item.menu = menu;
    [self start];
}

- (NSArray<NSRunningApplication *> *)clients {
    return [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.openai.codex"];
}

- (void)showChat:(id)sender {
    NSRunningApplication *client = self.clients.firstObject;
    if (!client.bundleURL || !self.child.running || self.stopping) return;
    // Sending a reopen event also restores the last closed window.
    [NSWorkspace.sharedWorkspace openApplicationAtURL:client.bundleURL
                                       configuration:NSWorkspaceOpenConfiguration.configuration
                                   completionHandler:nil];
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    [self showChat:nil];
    return NO;
}

- (void)fail:(NSString *)detail {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Orbit 未能加载主题";
    alert.informativeText = detail.length ? detail : @"请检查 ChatGPT 和 Node.js 是否可用，然后重试。";
    [NSApp activateIgnoringOtherApps:YES];
    [alert runModal];
    [NSApp terminate:nil];
}

- (void)offerRestart {
    NSArray *clients = self.clients;
    if (clients.count != 1 || self.restarting) {
        [self fail:@"请保存工作，用 ⌘Q 完全退出 ChatGPT，再打开 ChatGPT + Orbit。"];
        return;
    }
    NSRunningApplication *client = clients.firstObject;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"重新启动 ChatGPT 以加载 Orbit？";
    alert.informativeText = @"当前 ChatGPT 未开启主题接口。请先保存工作。重启后，其他本机进程也可能通过本地调试端口访问 ChatGPT。";
    [alert addButtonWithTitle:@"取消"].keyEquivalent = @"\033";
    [alert addButtonWithTitle:@"重新启动"];
    [NSApp activateIgnoringOtherApps:YES];
    if ([alert runModal] != NSAlertSecondButtonReturn) {
        [NSApp terminate:nil];
        return;
    }
    self.restarting = YES;
    if (!client.terminated && ![client terminate]) {
        [self fail:@"无法请求 ChatGPT 退出。请保存工作，用 ⌘Q 退出后再试。"];
        return;
    }
    // Respect the client's quit confirmation. Never force-quit it.
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:45];
    [NSTimer scheduledTimerWithTimeInterval:0.4 repeats:YES block:^(NSTimer *timer) {
        if (self.stopping) {
            [timer invalidate];
        } else if (client.terminated) {
            [timer invalidate];
            [self start];
        } else if (deadline.timeIntervalSinceNow <= 0) {
            [timer invalidate];
            [self fail:@"ChatGPT 仍在运行。Orbit 已取消启动，没有强制退出应用。"];
        }
    }];
}

- (void)start {
    NSURL *script = [NSBundle.mainBundle.resourceURL URLByAppendingPathComponent:@"Orbit/Orbit.command"];
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/bin/zsh"];
    task.arguments = @[@"-f", script.path, @"--background"];
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    NSPipe *errors = [NSPipe pipe];
    task.standardError = errors;
    self.child = task;
    task.terminationHandler = ^(NSTask *finished) {
        NSData *data = errors.fileHandleForReading.readDataToEndOfFile;
        NSString *reason = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.child = nil;
            if (self.stopping) {
                [NSApp replyToApplicationShouldTerminate:YES];
            } else if (finished.terminationStatus == 0) {
                [NSApp terminate:nil];
            } else if (finished.terminationStatus == 2 && finished.terminationReason == NSTaskTerminationReasonExit) {
                [self offerRestart];
            } else {
                [self fail:reason];
            }
        });
    };
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) {
        self.child = nil;
        [self fail:error.localizedDescription];
    }
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    if (!self.child.running) return NSTerminateNow;
    self.stopping = YES;
    [self.child terminate]; // SIGTERM lets the companion remove the theme first.
    return NSTerminateLater;
}

@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        static OrbitDelegate *delegate;
        delegate = [OrbitDelegate new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
