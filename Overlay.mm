#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import 
#import 
#if __has_include("lua.h")
extern "C" {
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
}
#define AX_LUA 1
#else
#define AX_LUA 0
#endif
static NSString * const kAXSavedScriptKey = @"com.alt.executor.savedScript";
static const size_t kAXMaxMemoryBytes = 32 * 1024 * 1024;
static const int kAXMaxInstructions = 1000000;
static UIColor *AXColor(NSString *hex, CGFloat alpha = 1.0) {
unsigned int value = 0;
NSString *clean = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
[[NSScanner scannerWithString:clean] scanHexInt:&value];
return [UIColor colorWithRed:((value >> 16) & 255) / 255.0
green:((value >> 8) & 255) / 255.0
blue:(value & 255) / 255.0
alpha:alpha];
}
@interface AXPassThroughWindow : UIWindow
@end
@implementation AXPassThroughWindow
• (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
UIView *hitView = [super hitTest:point withEvent:event];
if (hitView == self || hitView == self.rootViewController.view) {
return nil;
}
return hitView;
}
@end
#if AX_LUA
struct AXLuaSandbox {
size_t usedMemory;
size_t maxMemory;
int instructionCount;
int maxInstructions;
bool aborted;
};
static void *AXLuaAlloc(void *ud, void *ptr, size_t osize, size_t nsize) {
AXLuaSandbox *sb = static_cast<AXLuaSandbox *>(ud);
if (nsize == 0) {
if (ptr) {
sb->usedMemory = (sb->usedMemory >= osize) ? (sb->usedMemory - osize) : 0;
std::free(ptr);
}
return nullptr;
}
size_t oldSize = ptr ? osize : 0;
if (nsize > oldSize && (sb->usedMemory + (nsize - oldSize)) > sb->maxMemory) {
return nullptr;
}
void *newPtr = std::realloc(ptr, nsize);
if (newPtr) {
sb->usedMemory = sb->usedMemory - oldSize + nsize;
}
return newPtr;
}
static void AXLuaHook(lua_State *L, lua_Debug *ar) {
AXLuaSandbox *sb = nullptr;
lua_getallocf(L, reinterpret_cast<void **>(&sb));
if (!sb) return;
sb->instructionCount += 1000;
if (sb->instructionCount > sb->maxInstructions) {
sb->aborted = true;
luaL_error(L, "Execution aborted: exceeded %d instruction limit.", sb->maxInstructions);
}
}
#endif
@interface AltExecutor : NSObject 
@property (nonatomic, strong) AXPassThroughWindow *window;
@property (nonatomic, strong) UIVisualEffectView *panel;
@property (nonatomic, strong) UIButton *launcher;
@property (nonatomic, strong) UITextView *editor;
@property (nonatomic, strong) UITextView *console;
@property (nonatomic, strong) UISegmentedControl *tabs;
@property (nonatomic, strong) UIButton *runButton;
@property (nonatomic, strong) UIButton *clearButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSMutableAttributedString *logBuffer;
@property (nonatomic, strong) NSDateFormatter *timeFormatter;
@property (nonatomic, strong) dispatch_queue_t luaQueue;
@property (nonatomic, assign) BOOL visible;
@property (nonatomic, assign) BOOL isRunning;
#if AX_LUA
@property (nonatomic, assign) lua_State *lua;
@property (nonatomic, assign) AXLuaSandbox *sandbox;
#endif
• (instancetype)shared;
• (void)initialize;
• (void)execute;
• (void)log:(NSString *)message level:(NSString *)level;
@end
static __weak AltExecutor *AXInstance = nil;
@implementation AltExecutor
• (instancetype)shared {
static AltExecutor *instance;
static dispatch_once_t once;
dispatch_once(&once, ^{
instance = [[AltExecutor alloc] init];
});
return instance;
}
• (instancetype)init {
self = [super init];
if (self) {
AXInstance = self;
_visible = NO;
_isRunning = NO;
_logBuffer = [[NSMutableAttributedString alloc] init];
_timeFormatter = [[NSDateFormatter alloc] init];
_timeFormatter.dateFormat = @"HH:mm:ss";
_luaQueue = dispatch_queue_create("com.alt.executor.lua", DISPATCH_QUEUE_SERIAL);[[NSNotificationCenter defaultCenter] addObserver:self
selector:@selector(keyboardWillChange:)
name:UIKeyboardWillChangeFrameNotification
object:nil];
}
return self;
}
• (void)dealloc {
[[NSNotificationCenter defaultCenter] removeObserver:self];
#if AX_LUA
if (self.lua) {
lua_close(self.lua);
self.lua = nullptr;
}
delete self.sandbox;
#endif
}
• (void)initialize {
if (self.window) return;UIWindowScene *activeScene = nil;
for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
if ([scene isKindOfClass:[UIWindowScene class]] &&
scene.activationState == UISceneActivationStateForegroundActive) {
activeScene = (UIWindowScene *)scene;
break;
}
}if (activeScene) {
self.window = [[AXPassThroughWindow alloc] initWithWindowScene:activeScene];
} else {
self.window = [[AXPassThroughWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
}self.window.windowLevel = UIWindowLevelAlert - 1;
self.window.backgroundColor = UIColor.clearColor;UIViewController *controller = [[UIViewController alloc] init];
controller.view.backgroundColor = UIColor.clearColor;
self.window.rootViewController = controller;[self createLauncher];
[self createPanel];self.window.hidden = NO;
[self log:@"AltExecutor v2.0 initialized." level:@"SYSTEM"];
}
• (void)createLauncher {
self.launcher = [UIButton buttonWithType:UIButtonTypeCustom];
self.launcher.frame = CGRectMake(18, 140, 54, 54);
self.launcher.backgroundColor = AXColor(@"#7487FF");
self.launcher.layer.cornerRadius = 18;
self.launcher.layer.borderWidth = 1.5;
self.launcher.layer.borderColor = AXColor(@"#A6B3FF", 0.45).CGColor;
self.launcher.layer.shadowColor = AXColor(@"#7487FF").CGColor;
self.launcher.layer.shadowOpacity = 0.45;
self.launcher.layer.shadowOffset = CGSizeMake(0, 4);
self.launcher.layer.shadowRadius = 10;[self.launcher setTitle:@"ALT" forState:UIControlStateNormal];
[self.launcher setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
self.launcher.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightHeavy];[self.launcher addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragLauncher:)];
[self.launcher addGestureRecognizer:pan];[self.window.rootViewController.view addSubview:self.launcher];
}
• (void)dragLauncher:(UIPanGestureRecognizer *)gesture {
CGPoint translation = [gesture translationInView:self.window];
CGPoint center = self.launcher.center;
center.x += translation.x;
center.y += translation.y;UIEdgeInsets safe = self.window.safeAreaInsets;
CGRect bounds = self.window.bounds;
CGFloat r = self.launcher.bounds.size.width / 2.0;center.x = MAX(r + 8, MIN(bounds.size.width - r - 8, center.x));
center.y = MAX(r + safe.top + 8, MIN(bounds.size.height - r - safe.bottom - 8, center.y));self.launcher.center = center;
[gesture setTranslation:CGPointZero inView:self.window];
}
• (void)createPanel {
CGRect screen = self.window.bounds;
CGFloat width = MIN(screen.size.width - 28, 380);
CGFloat height = MIN(screen.size.height - 120, 520);UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
self.panel = [[UIVisualEffectView alloc] initWithEffect:blur];
self.panel.frame = CGRectMake((screen.size.width - width) / 2.0,
(screen.size.height - height) / 2.0,
width,
height);
self.panel.backgroundColor = AXColor(@"#10121A", 0.88);
self.panel.layer.cornerRadius = 18;
self.panel.layer.borderWidth = 1.0;
self.panel.layer.borderColor = AXColor(@"#2E344D").CGColor;
self.panel.clipsToBounds = YES;
self.panel.hidden = YES;[self.window.rootViewController.view addSubview:self.panel];[self createHeader];
[self createNavigation];
[self createWorkspace];
[self createFooter];
[self layoutWorkspace];
}
• (void)createHeader {
CGFloat width = self.panel.bounds.size.width;UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 58)];
header.backgroundColor = AXColor(@"#171A26", 0.92);
[self.panel.contentView addSubview:header];UIView *divider = [[UIView alloc] initWithFrame:CGRectMake(0, 57.5, width, 0.5)];
divider.backgroundColor = AXColor(@"#2E344D");
[header addSubview:divider];UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, width - 70, 22)];
title.text = @"ALTEXECUTOR";
title.textColor = UIColor.whiteColor;
title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightHeavy];
[header addSubview:title];UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(16, 33, width - 70, 14)];
subtitle.text = @"SANDBOXED LUA 5.4 RUNTIME";
subtitle.textColor = AXColor(@"#858CA8");
subtitle.font = [UIFont systemFontOfSize:9 weight:UIFontWeightSemibold];
[header addSubview:subtitle];UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
close.frame = CGRectMake(width - 44, 14, 30, 30);
close.backgroundColor = AXColor(@"#23283B");
close.layer.cornerRadius = 15;
[close setTitle:@"✕" forState:UIControlStateNormal];
close.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
[close setTitleColor:AXColor(@"#AAB0C6") forState:UIControlStateNormal];
[close addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
[header addSubview:close];UIPanGestureRecognizer *drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragPanel:)];
[header addGestureRecognizer:drag];
}
• (void)dragPanel:(UIPanGestureRecognizer *)gesture {
CGPoint translation = [gesture translationInView:self.window];
CGPoint center = self.panel.center;
center.x += translation.x;
center.y += translation.y;CGRect bounds = self.window.bounds;
CGFloat hw = self.panel.bounds.size.width / 2.0;
CGFloat hh = self.panel.bounds.size.height / 2.0;center.x = MAX(hw + 6, MIN(bounds.size.width - hw - 6, center.x));
center.y = MAX(hh + 20, MIN(bounds.size.height - hh - 20, center.y));self.panel.center = center;
[gesture setTranslation:CGPointZero inView:self.window];
}
• (void)createNavigation {
CGFloat width = self.panel.bounds.size.width;
self.tabs = [[UISegmentedControl alloc] initWithItems:@[@"Split View", @"Editor", @"Console"]];
self.tabs.frame = CGRectMake(14, 68, width - 28, 32);
self.tabs.selectedSegmentIndex = 0;
self.tabs.backgroundColor = AXColor(@"#0B0D14");
self.tabs.selectedSegmentTintColor = AXColor(@"#7487FF");[self.tabs setTitleTextAttributes:@{NSForegroundColorAttributeName: AXColor(@"#858CA8"),
NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]}
forState:UIControlStateNormal];
[self.tabs setTitleTextAttributes:@{NSForegroundColorAttributeName: UIColor.whiteColor,
NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightBold]}
forState:UIControlStateSelected];[self.tabs addTarget:self action:@selector(layoutWorkspace) forControlEvents:UIControlEventValueChanged];
[self.panel.contentView addSubview:self.tabs];
}
• (void)createWorkspace {
self.editor = [[UITextView alloc] init];
self.editor.delegate = self;
self.editor.backgroundColor = AXColor(@"#0B0D14");
self.editor.textColor = AXColor(@"#E2E7FF");
self.editor.tintColor = AXColor(@"#7487FF");
self.editor.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
self.editor.layer.cornerRadius = 10;
self.editor.layer.borderWidth = 1.0;
self.editor.layer.borderColor = AXColor(@"#252A3D").CGColor;
self.editor.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
self.editor.autocorrectionType = UITextAutocorrectionTypeNo;
self.editor.autocapitalizationType = UITextAutocapitalizationTypeNone;
self.editor.spellCheckingType = UITextSpellCheckingTypeNo;
self.editor.smartQuotesType = UITextSmartQuotesTypeNo;
self.editor.smartDashesType = UITextSmartDashesTypeNo;NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kAXSavedScriptKey];
self.editor.text = saved.length > 0 ? saved : @"-- AltExecutor v2.0\nprint("Hello from Lua 5.4!")\n";
[self.panel.contentView addSubview:self.editor];self.console = [[UITextView alloc] init];
self.console.backgroundColor = AXColor(@"#090B10");
self.console.layer.cornerRadius = 10;
self.console.layer.borderWidth = 1.0;
self.console.layer.borderColor = AXColor(@"#252A3D").CGColor;
self.console.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
self.console.editable = NO;
[self.panel.contentView addSubview:self.console];
}
• (void)createFooter {
CGFloat width = self.panel.bounds.size.width;
CGFloat height = self.panel.bounds.size.height;CGFloat btnY = height - 64;
CGFloat clearWidth = 76;
CGFloat runWidth = width - 28 - clearWidth - 8;
self.runButton = [UIButton buttonWithType:UIButtonTypeCustom];
self.runButton.frame = CGRectMake(14, btnY, runWidth, 36);
self.runButton.backgroundColor = AXColor(@"#7487FF");
self.runButton.layer.cornerRadius = 9;
[self.runButton setTitle:@"▶  EXECUTE" forState:UIControlStateNormal];
[self.runButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
self.runButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
[self.runButton addTarget:self action:@selector(execute) forControlEvents:UIControlEventTouchUpInside];
[self.panel.contentView addSubview:self.runButton];
self.clearButton = [UIButton buttonWithType:UIButtonTypeCustom];
self.clearButton.frame = CGRectMake(14 + runWidth + 8, btnY, clearWidth, 36);
self.clearButton.backgroundColor = AXColor(@"#1D2130");
self.clearButton.layer.cornerRadius = 9;
self.clearButton.layer.borderWidth = 1.0;
self.clearButton.layer.borderColor = AXColor(@"#2E344D").CGColor;
[self.clearButton setTitle:@"CLEAR" forState:UIControlStateNormal];
[self.clearButton setTitleColor:AXColor(@"#AAB0C6") forState:UIControlStateNormal];
self.clearButton.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
[self.clearButton addTarget:self action:@selector(clearConsole) forControlEvents:UIControlEventTouchUpInside];
[self.panel.contentView addSubview:self.clearButton];
self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, height - 22, width - 32, 14)];
#if AX_LUA
self.statusLabel.text = @"● LUA 5.4 READY  •  32MB / 1M OPS SANDBOX";
self.statusLabel.textColor = AXColor(@"#63D9A0");
#else
self.statusLabel.text = @"● LUA RUNTIME NOT LINKED";
self.statusLabel.textColor = AXColor(@"#E5AE62");
#endif
self.statusLabel.font = [UIFont systemFontOfSize:9 weight:UIFontWeightSemibold];
[self.panel.contentView addSubview:self.statusLabel];
}
• (void)layoutWorkspace {
CGFloat width = self.panel.bounds.size.width - 28;
CGFloat top = 110;
CGFloat bottom = self.panel.bounds.size.height - 74;
CGFloat available = bottom - top;NSInteger mode = self.tabs.selectedSegmentIndex;
if (mode == 0) {
self.editor.hidden = NO;
self.console.hidden = NO;
CGFloat editorH = floor(available * 0.62);
CGFloat consoleH = available - editorH - 8;
self.editor.frame = CGRectMake(14, top, width, editorH);
self.console.frame = CGRectMake(14, top + editorH + 8, width, consoleH);
} else if (mode == 1) {
self.editor.hidden = NO;
self.console.hidden = YES;
self.editor.frame = CGRectMake(14, top, width, available);
} else {
self.editor.hidden = YES;
self.console.hidden = NO;
self.console.frame = CGRectMake(14, top, width, available);
}
}
• (void)textViewDidChange:(UITextView *)textView {
if (textView == self.editor) {
[[NSUserDefaults standardUserDefaults] setObject:self.editor.text forKey:kAXSavedScriptKey];
}
}
• (void)keyboardWillChange:(NSNotification *)note {
if (self.panel.hidden) return;
CGRect kbFrame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
CGRect screen = self.window.bounds;if (kbFrame.origin.y < screen.size.height) {
CGFloat targetY = MAX(24, kbFrame.origin.y - self.panel.bounds.size.height - 10);
[UIView animateWithDuration:0.25 animations:^{
CGRect f = self.panel.frame;
f.origin.y = targetY;
self.panel.frame = f;
}];
}
}
• (void)log:(NSString *)message level:(NSString *)level {
dispatch_async(dispatch_get_main_queue(), ^{
NSString *timestamp = [self.timeFormatter stringFromDate:[NSDate date]];
UIColor *levelColor = AXColor(@"#8295FF");if ([level isEqualToString:@"ERROR"]) levelColor = AXColor(@"#FF6B81");
else if ([level isEqualToString:@"WARN"]) levelColor = AXColor(@"#F5B971");
else if ([level isEqualToString:@"SUCCESS"]) levelColor = AXColor(@"#63D9A0");
else if ([level isEqualToString:@"SYSTEM"]) levelColor = AXColor(@"#858CA8");UIFont *font = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightRegular];
UIFont *boldFont = [UIFont monospacedSystemFontOfSize:10.5 weight:UIFontWeightBold];NSAttributedString *timeAttr = [[NSAttributedString alloc]
initWithString:[NSString stringWithFormat:@"[%@] ", timestamp]
attributes:@{NSForegroundColorAttributeName: AXColor(@"#5C6480"), NSFontAttributeName: font}];NSAttributedString *lvlAttr = [[NSAttributedString alloc]
initWithString:[NSString stringWithFormat:@"[%@] ", level]
attributes:@{NSForegroundColorAttributeName: levelColor, NSFontAttributeName: boldFont}];NSAttributedString *msgAttr = [[NSAttributedString alloc]
initWithString:[NSString stringWithFormat:@"%@\n", message ?: @""]
attributes:@{NSForegroundColorAttributeName: AXColor(@"#D5DCF2"), NSFontAttributeName: font}];[self.logBuffer appendAttributedString:timeAttr];
[self.logBuffer appendAttributedString:lvlAttr];
[self.logBuffer appendAttributedString:msgAttr];self.console.attributedText = self.logBuffer;
if (self.console.text.length > 0) {
[self.console scrollRangeToVisible:NSMakeRange(self.console.text.length - 1, 1)];
}
});
}
• (void)clearConsole {
[self.logBuffer deleteCharactersInRange:NSMakeRange(0, self.logBuffer.length)];
self.console.attributedText = self.logBuffer;
}
#if AX_LUA
static int AXLuaPrint(lua_State *L) {
int count = lua_gettop(L);
NSMutableArray *parts = [NSMutableArray arrayWithCapacity:count];
for (int i = 1; i <= count; i++) {
size_t length = 0;
const char *value = luaL_tolstring(L, i, &length);
if (value) {
NSString *str = [[NSString alloc] initWithBytes:value length:length encoding:NSUTF8StringEncoding];
[parts addObject:str ?: @""];
}
lua_pop(L, 1);
}
NSString *output = [parts componentsJoinedByString:@"\t"];
[AXInstance log:output level:@"INFO"];
return 0;
}
• (BOOL)ensureLuaState {
if (self.lua) return YES;self.sandbox = new AXLuaSandbox{0, kAXMaxMemoryBytes, 0, kAXMaxInstructions, false};
self.lua = lua_newstate(AXLuaAlloc, self.sandbox);if (!self.lua) {
delete self.sandbox;
self.sandbox = nullptr;
return NO;
}luaL_requiref(self.lua, "_G", luaopen_base, 1);
lua_pop(self.lua, 1);
luaL_requiref(self.lua, LUA_TABLIBNAME, luaopen_table, 1);
lua_pop(self.lua, 1);
luaL_requiref(self.lua, LUA_STRLIBNAME, luaopen_string, 1);
lua_pop(self.lua, 1);
luaL_requiref(self.lua, LUA_MATHLIBNAME, luaopen_math, 1);
lua_pop(self.lua, 1);
luaL_requiref(self.lua, LUA_UTF8LIBNAME, luaopen_utf8, 1);
lua_pop(self.lua, 1);lua_pushnil(self.lua);
lua_setglobal(self.lua, "dofile");
lua_pushnil(self.lua);
lua_setglobal(self.lua, "loadfile");lua_pushcfunction(self.lua, AXLuaPrint);
lua_setglobal(self.lua, "print");lua_sethook(self.lua, AXLuaHook, LUA_MASKCOUNT, 1000);
return YES;
}
#endif
• (void)execute {
[self.editor resignFirstResponder];if (self.isRunning) {
[self log:@"A script is already running." level:@"WARN"];
return;
}NSString *source = [self.editor.text copy];
if (source.length == 0) {
[self log:@"Editor is empty." level:@"WARN"];
return;
}
#if AX_LUA
self.isRunning = YES;
self.runButton.enabled = NO;
self.runButton.alpha = 0.6;
[self.runButton setTitle:@"RUNNING..." forState:UIControlStateNormal];
dispatch_async(self.luaQueue, ^{
if (![self ensureLuaState]) {
[self log:@"Failed to allocate Lua 5.4 VM." level:@"ERROR"];
[self finishExecution];
return;
}
self.sandbox->instructionCount = 0;
self.sandbox->aborted = false;
int status = luaL_loadbuffer(self.lua, source.UTF8String, strlen(source.UTF8String), "=AltExecutor");
if (status == LUA_OK) {
status = lua_pcall(self.lua, 0, LUA_MULTRET, 0);
}
if (status != LUA_OK) {
const char *err = lua_tostring(self.lua, -1);
NSString *msg = err ? [NSString stringWithUTF8String:err] : @"Unknown Lua runtime error.";
[self log:msg level:@"ERROR"];
lua_pop(self.lua, 1);
} else {
[self log:@"Execution completed." level:@"SUCCESS"];
}
[self finishExecution];
});
#else
[self log:@"Lua 5.4 runtime is not linked." level:@"ERROR"];
#endif
}
• (void)finishExecution {
dispatch_async(dispatch_get_main_queue(), ^{
self.isRunning = NO;
self.runButton.enabled = YES;
self.runButton.alpha = 1.0;
[self.runButton setTitle:@"▶  EXECUTE" forState:UIControlStateNormal];
});
}
• (void)toggle {
[self.editor resignFirstResponder];
self.visible = !self.visible;if (self.visible) {
self.panel.hidden = NO;
self.panel.alpha = 0.0;
self.panel.transform = CGAffineTransformMakeScale(0.94, 0.94);[UIView animateWithDuration:0.22
delay:0
usingSpringWithDamping:0.85
initialSpringVelocity:0.6
options:UIViewAnimationOptionCurveEaseOut
animations:^{
self.panel.alpha = 1.0;
self.panel.transform = CGAffineTransformIdentity;
} completion:nil];
} else {
[UIView animateWithDuration:0.16
animations:^{
self.panel.alpha = 0.0;
self.panel.transform = CGAffineTransformMakeScale(0.95, 0.95);
} completion:^(BOOL finished) {
self.panel.hidden = YES;
self.panel.transform = CGAffineTransformIdentity;
}];
}
}
@end
extern "C" void AltExecutorInitialize(void) {
dispatch_async(dispatch_get_main_queue(), ^{
[[AltExecutor shared] initialize];
});
}
attribute((constructor))
static void AltExecutorAutoEntry(void) {
[[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
object:nil
queue:[NSOperationQueue mainQueue]
usingBlock:^(NSNotification * _Nonnull note) {
dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
dispatch_get_main_queue(), ^{
[[AltExecutor shared] initialize];
});
}];
}
