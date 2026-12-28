
#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>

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

static UIColor *AXColor(NSString *hex) {
    unsigned int value = 0;
    [[NSScanner scannerWithString:
      [hex stringByReplacingOccurrencesOfString:@"#" withString:@""]]
     scanHexInt:&value];

    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0
                           green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0
                           alpha:1.0];
}

@interface AltExecutor : NSObject

@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UIButton *launcher;
@property(nonatomic,strong) UITextView *editor;
@property(nonatomic,strong) UITextView *console;
@property(nonatomic,strong) UISegmentedControl *tabs;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic) BOOL visible;

#if AX_LUA
@property(nonatomic) lua_State *lua;
#endif

+ (instancetype)shared;
- (void)initialize;
- (void)execute;
- (void)log:(NSString *)message level:(NSString *)level;

@end

static __weak AltExecutor *AXInstance;

@implementation AltExecutor

+ (instancetype)shared {
    static AltExecutor *instance;
    static dispatch_once_t once;

    dispatch_once(&once, ^{
        instance = [[AltExecutor alloc] init];
    });

    return instance;
}

- (instancetype)init {
    self = [super init];

    if (self) {
        AXInstance = self;
        self.visible = NO;
    }

    return self;
}

- (void)initialize {
    if (self.window) return;

    CGRect screen = UIScreen.mainScreen.bounds;

    self.window = [[UIWindow alloc] initWithFrame:screen];
    self.window.windowLevel = UIWindowLevelAlert - 1;
    self.window.backgroundColor = UIColor.clearColor;

    UIViewController *controller = [UIViewController new];
    controller.view.backgroundColor = UIColor.clearColor;
    self.window.rootViewController = controller;

    [self createLauncher];
    [self createPanel];

    self.window.hidden = NO;
}

- (void)createLauncher {
    self.launcher = [UIButton buttonWithType:UIButtonTypeCustom];
    self.launcher.frame = CGRectMake(18, 180, 56, 56);
    self.launcher.backgroundColor = AXColor(@"#7487FF");
    self.launcher.layer.cornerRadius = 18;
    self.launcher.layer.shadowColor = AXColor(@"#7487FF").CGColor;
    self.launcher.layer.shadowOpacity = 0.35;
    self.launcher.layer.shadowRadius = 12;

    [self.launcher setTitle:@"ALT" forState:UIControlStateNormal];
    self.launcher.titleLabel.font = [UIFont boldSystemFontOfSize:15];

    [self.launcher addTarget:self
                      action:@selector(toggle)
            forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan =
        [[UIPanGestureRecognizer alloc]
         initWithTarget:self action:@selector(dragLauncher:)];

    [self.launcher addGestureRecognizer:pan];

    [self.window.rootViewController.view addSubview:self.launcher];
}

- (void)dragLauncher:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.window];

    CGPoint center = self.launcher.center;
    center.x += translation.x;
    center.y += translation.y;

    CGRect bounds = self.window.bounds;

    center.x = MAX(28, MIN(bounds.size.width - 28, center.x));
    center.y = MAX(28, MIN(bounds.size.height - 28, center.y));

    self.launcher.center = center;

    [gesture setTranslation:CGPointZero inView:self.window];
}

- (void)createPanel {
    CGFloat width = MIN(UIScreen.mainScreen.bounds.size.width - 28, 420);
    CGFloat height = MIN(UIScreen.mainScreen.bounds.size.height - 100, 570);

    self.panel = [[UIView alloc]
        initWithFrame:CGRectMake(
            (UIScreen.mainScreen.bounds.size.width - width) / 2,
            90,
            width,
            height
        )];

    self.panel.backgroundColor = AXColor(@"#10121A");
    self.panel.layer.cornerRadius = 18;
    self.panel.layer.borderWidth = 1;
    self.panel.layer.borderColor = AXColor(@"#292E42").CGColor;
    self.panel.clipsToBounds = YES;
    self.panel.hidden = YES;

    [self.window.rootViewController.view addSubview:self.panel];

    [self createHeader];
    [self createNavigation];
    [self createEditor];
    [self createConsole];
    [self createActions];
}

- (void)createHeader {
    CGFloat width = self.panel.bounds.size.width;

    UIView *header = [[UIView alloc]
        initWithFrame:CGRectMake(0, 0, width, 64)];

    header.backgroundColor = AXColor(@"#171A26");

    [self.panel addSubview:header];

    UILabel *title = [[UILabel alloc]
        initWithFrame:CGRectMake(16, 9, width - 80, 26)];

    title.text = @"ALTEXECUTOR";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont boldSystemFontOfSize:17];

    [header addSubview:title];

    UILabel *subtitle = [[UILabel alloc]
        initWithFrame:CGRectMake(16, 35, width - 80, 16)];

    subtitle.text = @"DYNAMIC LUA ENVIRONMENT";
    subtitle.textColor = AXColor(@"#858CA8");
    subtitle.font = [UIFont systemFontOfSize:9];

    [header addSubview:subtitle];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(width - 44, 12, 30, 30);

    [close setTitle:@"×" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:25];
    [close setTitleColor:AXColor(@"#AAB0C6")
                forState:UIControlStateNormal];

    [close addTarget:self
              action:@selector(toggle)
    forControlEvents:UIControlEventTouchUpInside];

    [header addSubview:close];

    UIPanGestureRecognizer *drag =
        [[UIPanGestureRecognizer alloc]
         initWithTarget:self action:@selector(dragPanel:)];

    [header addGestureRecognizer:drag];
}

- (void)dragPanel:(UIPanGestureRecognizer *)gesture {
    CGPoint translation = [gesture translationInView:self.window];

    CGPoint center = self.panel.center;
    center.x += translation.x;
    center.y += translation.y;

    CGRect bounds = self.window.bounds;

    CGFloat halfWidth = self.panel.bounds.size.width / 2;
    CGFloat halfHeight = self.panel.bounds.size.height / 2;

    center.x = MAX(halfWidth, MIN(bounds.size.width - halfWidth, center.x));
    center.y = MAX(halfHeight, MIN(bounds.size.height - halfHeight, center.y));

    self.panel.center = center;

    [gesture setTranslation:CGPointZero inView:self.window];
}

- (void)createNavigation {
    self.tabs = [[UISegmentedControl alloc]
        initWithItems:@[@"Editor", @"Console"]];

    self.tabs.frame = CGRectMake(
        14, 76,
        self.panel.bounds.size.width - 28,
        34
    );

    self.tabs.selectedSegmentIndex = 0;
    self.tabs.selectedSegmentTintColor = AXColor(@"#7487FF");

    [self.tabs addTarget:self
                  action:@selector(changeTab:)
        forControlEvents:UIControlEventValueChanged];

    [self.panel addSubview:self.tabs];
}

- (void)createEditor {
    CGFloat width = self.panel.bounds.size.width;

    self.editor = [[UITextView alloc]
        initWithFrame:CGRectMake(14, 122, width - 28, 255)];

    self.editor.backgroundColor = AXColor(@"#0B0D14");
    self.editor.textColor = AXColor(@"#D8DDF4");
    self.editor.tintColor = AXColor(@"#8295FF");
    self.editor.font = [UIFont monospacedSystemFontOfSize:12
                                                  weight:UIFontWeightRegular];

    self.editor.layer.cornerRadius = 10;
    self.editor.layer.borderWidth = 1;
    self.editor.layer.borderColor = AXColor(@"#292E42").CGColor;

    self.editor.textContainerInset = UIEdgeInsetsMake(14, 12, 14, 12);

    self.editor.autocorrectionType = UITextAutocorrectionTypeNo;
    self.editor.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.editor.spellCheckingType = UITextSpellCheckingTypeNo;

    self.editor.text =
        @"-- AltExecutor\n\nprint(\"Hello, world!\")";

    [self.panel addSubview:self.editor];
}

- (void)createConsole {
    CGFloat width = self.panel.bounds.size.width;

    self.console = [[UITextView alloc]
        initWithFrame:CGRectMake(14, 390, width - 28, 116)];

    self.console.backgroundColor = AXColor(@"#0B0D14");
    self.console.textColor = AXColor(@"#A8B4D3");
    self.console.font = [UIFont monospacedSystemFontOfSize:10
                                                   weight:UIFontWeightRegular];

    self.console.layer.cornerRadius = 9;
    self.console.editable = NO;
    self.console.text = @"[SYSTEM] AltExecutor initialized.";

    [self.panel addSubview:self.console];
}

- (void)createActions {
    CGFloat width = self.panel.bounds.size.width;

    UIButton *run = [UIButton buttonWithType:UIButtonTypeCustom];

    run.frame = CGRectMake(14, 520, width - 28, 38);
    run.backgroundColor = AXColor(@"#7487FF");
    run.layer.cornerRadius = 9;

    [run setTitle:@"▶   EXECUTE LUA"
          forState:UIControlStateNormal];

    run.titleLabel.font = [UIFont boldSystemFontOfSize:12];

    [run setTitleColor:UIColor.whiteColor
              forState:UIControlStateNormal];

    [run addTarget:self
            action:@selector(execute)
  forControlEvents:UIControlEventTouchUpInside];

    [self.panel addSubview:run];

    self.status = [[UILabel alloc]
        initWithFrame:CGRectMake(
            16,
            self.panel.bounds.size.height - 22,
            width - 32,
            14
        )];

#if AX_LUA
    self.status.text = @"● LUA RUNTIME AVAILABLE";
    self.status.textColor = AXColor(@"#63D9A0");
#else
    self.status.text = @"● LUA RUNTIME NOT LINKED";
    self.status.textColor = AXColor(@"#E5AE62");
#endif

    self.status.font = [UIFont systemFontOfSize:9
                                         weight:UIFontWeightMedium];

    [self.panel addSubview:self.status];
}

- (void)changeTab:(UISegmentedControl *)sender {
    BOOL editor = sender.selectedSegmentIndex == 0;

    self.editor.hidden = !editor;

    if (editor) {
        self.console.frame = CGRectMake(
            14, 390,
            self.panel.bounds.size.width - 28,
            116
        );
    } else {
        self.console.frame = CGRectMake(
            14, 122,
            self.panel.bounds.size.width - 28,
            384
        );
    }
}

- (void)log:(NSString *)message level:(NSString *)level {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"HH:mm:ss";

    NSString *entry = [NSString stringWithFormat:
        @"[%@] [%@] %@\n",
        [formatter stringFromDate:NSDate.date],
        level,
        message
    ];

    dispatch_async(dispatch_get_main_queue(), ^{
        self.console.text =
            [self.console.text stringByAppendingString:entry];

        [self.console scrollRangeToVisible:
            NSMakeRange(self.console.text.length, 0)];
    });
}

#if AX_LUA

static int AXLuaPrint(lua_State *L) {
    int count = lua_gettop(L);
    NSMutableArray *parts = [NSMutableArray array];

    for (int i = 1; i <= count; i++) {
        size_t length = 0;
        const char *value = luaL_tolstring(L, i, &length);

        if (value) {
            NSString *string =
                [[NSString alloc] initWithBytes:value
                                         length:length
                                       encoding:NSUTF8StringEncoding];

            if (string) [parts addObject:string];
            lua_pop(L, 1);
        }
    }

    NSString *output = [parts componentsJoinedByString:@"\t"];

    dispatch_async(dispatch_get_main_queue(), ^{
        [AXInstance log:output level:@"INFO"];
    });

    return 0;
}

#endif

- (void)execute {
    NSString *source = self.editor.text;

    if (source.length == 0) {
        [self log:@"Empty script." level:@"WARN"];
        return;
    }

#if AX_LUA

    if (!self.lua) {
        self.lua = luaL_newstate();

        if (!self.lua) {
            [self log:@"Lua initialization failed." level:@"ERROR"];
            return;
        }

        luaL_requiref(self.lua, "_G", luaopen_base, 1);
        lua_pop(self.lua, 1);

        luaL_requiref(self.lua, LUA_TABLIBNAME, luaopen_table, 1);
        lua_pop(self.lua, 1);

        luaL_requiref(self.lua, LUA_STRLIBNAME, luaopen_string, 1);
        lua_pop(self.lua, 1);

        luaL_requiref(self.lua, LUA_MATHLIBNAME, luaopen_math, 1);
        lua_pop(self.lua, 1);

        luaL_requiref(self.lua, LUA_UTF8LIBNAME, luaopen_utf8, 1);
        lua_pop(self.lua, 1);

        lua_pushcfunction(self.lua, AXLuaPrint);
        lua_setglobal(self.lua, "print");
    }

    [self log:@"Executing script..." level:@"INFO"];

    int result = luaL_loadstring(self.lua, source.UTF8String);

    if (result == LUA_OK) {
        result = lua_pcall(self.lua, 0, LUA_MULTRET, 0);
    }

    if (result != LUA_OK) {
        const char *error = lua_tostring(self.lua, -1);

        NSString *message = error
            ? [NSString stringWithUTF8String:error]
            : @"Unknown Lua error.";

        [self log:message level:@"ERROR"];
        lua_pop(self.lua, 1);
    } else {
        [self log:@"Execution completed." level:@"SUCCESS"];
    }

#else

    [self log:@"Lua runtime is not linked." level:@"ERROR"];

#endif
}

- (void)toggle {
    self.visible = !self.visible;

    self.panel.hidden = !self.visible;

    if (self.visible) {
        self.panel.alpha = 0;

        [UIView animateWithDuration:0.22 animations:^{
            self.panel.alpha = 1;
        }];
    }
}

- (void)show {
    self.window.hidden = NO;
    self.panel.hidden = NO;
    self.visible = YES;
}

- (void)hide {
    self.panel.hidden = YES;
    self.visible = NO;
}

@end

extern "C" void AltExecutorInitialize(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[AltExecutor shared] initialize];
    });
}
