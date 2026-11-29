#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#import <substrate.h>

static NSString *const kEnabled = @"gm.crosshair";
static NSString *const kRapid = @"gm.rapid";
static NSString *const kRecoil = @"gm.recoil";
static NSString *const kStrength = @"gm.strength";
static NSString *const kStealth = @"gm.stealth";
static NSString *const kESP = @"gm.esp";
static NSString *const kAimbot = @"gm.aimbot";
static NSString *const kSmooth = @"gm.smooth";

static CGFloat GMClamp(CGFloat value, CGFloat minimum, CGFloat maximum) {
    return MIN(MAX(value, minimum), maximum);
}

@interface GMTarget : NSObject
@property (nonatomic, assign) CGRect box;
@property (nonatomic, assign) CFTimeInterval seen;
@property (nonatomic, assign) BOOL visibleNow;
@end
@implementation GMTarget
@end

@interface GMVision : NSObject
@property (nonatomic, strong) NSMutableArray<GMTarget *> *targets;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, assign) BOOL processing;
@property (nonatomic, assign) CGSize outputSize;
@property (nonatomic, assign) UIInterfaceOrientation orientation;
+ (instancetype)shared;
- (void)start;
- (NSArray<GMTarget *> *)snapshot;
@end

@implementation GMVision
+ (instancetype)shared {
    static GMVision *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [GMVision new]; });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _targets = [NSMutableArray new];
        _queue = dispatch_queue_create("com.gh0st77.ghostmenu.vision", DISPATCH_QUEUE_SERIAL);
        _outputSize = CGSizeMake(416, 234);
        _orientation = UIInterfaceOrientationLandscapeRight;
    }
    return self;
}

- (NSArray<GMTarget *> *)snapshot {
    @synchronized (self) { return self.targets.copy; }
}

- (void)publish:(NSArray<GMTarget *> *)newTargets {
    CFTimeInterval now = CACurrentMediaTime();
    dispatch_async(dispatch_get_main_queue(), ^{
        @synchronized (self) {
            for (GMTarget *fresh in newTargets) {
                GMTarget *best = nil;
                CGFloat bestDistance = CGFLOAT_MAX;
                CGPoint center = CGPointMake(CGRectGetMidX(fresh.box), CGRectGetMidY(fresh.box));
                for (GMTarget *old in self.targets) {
                    CGPoint oldCenter = CGPointMake(CGRectGetMidX(old.box), CGRectGetMidY(old.box));
                    CGFloat distance = hypot(center.x - oldCenter.x, center.y - oldCenter.y);
                    if (distance < bestDistance && distance < MAX(old.box.size.width, 70)) {
                        best = old;
                        bestDistance = distance;
                    }
                }
                if (best) {
                    best.box = fresh.box;
                    best.seen = now;
                    best.visibleNow = YES;
                } else {
                    fresh.seen = now;
                    [self.targets addObject:fresh];
                }
            }
            NSIndexSet *expired = [self.targets indexesOfObjectsPassingTest:^BOOL(GMTarget *target, NSUInteger index, BOOL *stop) {
                return now - target.seen > 2.5;
            }];
            [self.targets removeObjectsAtIndexes:expired];
        }
        self.processing = NO;
    });
}

- (void)process:(CGImageRef)image {
    size_t width = CGImageGetWidth(image);
    size_t height = CGImageGetHeight(image);
    if (width < 32 || height < 32) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.processing = NO; });
        return;
    }
    NSMutableData *data = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(data.mutableBytes, width, height, 8, width * 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.processing = NO; });
        return;
    }
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    CGContextRelease(context);

    const uint8_t *pixels = data.bytes;
    uint8_t *mask = calloc(width * height, 1);
    for (size_t y = (size_t)(height * 0.10); y < (size_t)(height * 0.78); y += 2) {
        for (size_t x = (size_t)(width * 0.06); x < (size_t)(width * 0.94); x += 2) {
            const uint8_t *p = pixels + (y * width + x) * 4;
            uint8_t r = p[0], g = p[1], b = p[2];
            if (r > 145 && r > g * 1.65 + 25 && r > b * 1.4 + 20 && g < 150) mask[y * width + x] = 1;
        }
    }

    NSMutableArray<GMTarget *> *found = [NSMutableArray new];
    int *stack = malloc(width * height * sizeof(int));
    for (size_t y = 0; y < height; y += 2) {
        for (size_t x = 0; x < width; x += 2) {
            size_t seed = y * width + x;
            if (!mask[seed]) continue;
            mask[seed] = 0;
            int top = 0;
            stack[top++] = (int)seed;
            size_t minX = x, maxX = x, minY = y, maxY = y, count = 0;
            while (top > 0 && count < 6000) {
                int value = stack[--top];
                size_t px = (size_t)value % width, py = (size_t)value / width;
                minX = MIN(minX, px); maxX = MAX(maxX, px);
                minY = MIN(minY, py); maxY = MAX(maxY, py);
                count++;
                for (int dy = -2; dy <= 2; dy += 2) {
                    for (int dx = -2; dx <= 2; dx += 2) {
                        long nx = (long)px + dx, ny = (long)py + dy;
                        if (nx < 0 || ny < 0 || nx >= (long)width || ny >= (long)height) continue;
                        size_t index = (size_t)ny * width + (size_t)nx;
                        if (mask[index] && top < (int)(width * height)) {
                            mask[index] = 0;
                            stack[top++] = (int)index;
                        }
                    }
                }
            }
            CGFloat w = maxX - minX + 2, h = maxY - minY + 2;
            if (count >= 3 && w >= 2 && h >= 2 && w < width * 0.20 && h < height * 0.13 && w / h > 0.25) {
                CGFloat boxWidth = MAX(w * 1.8, 15);
                CGFloat boxHeight = MAX(h * 7.0, 38);
                GMTarget *target = [GMTarget new];
                target.box = CGRectMake(minX + w / 2 - boxWidth / 2, maxY + h - boxHeight, boxWidth, boxHeight);
                target.visibleNow = YES;
                [found addObject:target];
            }
        }
    }
    free(stack);
    free(mask);
    [self publish:found];
}

- (void)capture:(UIView *)source {
    if (self.processing || !source.window || source.bounds.size.width < 100) return;
    self.processing = YES;
    CGFloat scale = self.outputSize.width / source.bounds.size.width;
    CGSize size = CGSizeMake(floor(source.bounds.size.width * scale), floor(source.bounds.size.height * scale));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *snapshot = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [source drawViewHierarchyInRect:(CGRect){CGPointZero, size} afterScreenUpdates:NO];
    }];
    CGImageRef image = CGImageCreateCopy(snapshot.CGImage);
    if (!image) { self.processing = NO; return; }
    dispatch_async(self.queue, ^{
        [self process:image];
        CGImageRelease(image);
    });
}

- (void)start {
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC, 35 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, ^{
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if (![defaults boolForKey:kESP] && ![defaults boolForKey:kAimbot]) return;
        for (UIWindow *window in UIApplication.sharedApplication.windows) {
            if (!window.hidden && window.alpha > 0.01 && window.windowLevel == UIWindowLevelNormal && window.bounds.size.width > 300) {
                [self capture:window.rootViewController.view];
                break;
            }
        }
    });
    dispatch_resume(timer);
}
@end

@interface GMESPView : UIView
@end
@implementation GMESPView
- (void)drawRect:(CGRect)rect {
    [super drawRect:rect];
    NSArray<GMTarget *> *targets = GMVision.shared.snapshot;
    CGPoint crosshair = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    for (GMTarget *target in targets) {
        UIColor *color = target.visibleNow ? UIColor.redColor : UIColor.orangeColor;
        [color setStroke];
        UIBezierPath *box = [UIBezierPath bezierPathWithRect:target.box];
        box.lineWidth = target.visibleNow ? 1.7 : 1.0;
        if (!target.visibleNow) [box setLineDash:(CGFloat[]){4, 4} count:2 phase:0];
        [box stroke];
        CGPoint head = CGPointMake(CGRectGetMidX(target.box), CGRectGetMinY(target.box));
        UIBezierPath *line = [UIBezierPath bezierPath];
        [line moveToPoint:crosshair];
        [line addLineToPoint:head];
        line.lineWidth = 0.7;
        UIColor *lineColor = [color colorWithAlphaComponent:0.55];
        [lineColor setStroke];
        [line stroke];
        NSString *text = target.visibleNow ? @"ENEMIGO" : @"ULT. CONTACTO";
        NSDictionary *attributes = @{NSFontAttributeName: [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightBold], NSForegroundColorAttributeName: color};
        [text drawAtPoint:CGPointMake(CGRectGetMinX(target.box), MAX(2, CGRectGetMinY(target.box) - 12)) withAttributes:attributes];
    }
}
@end

@interface GMPanel : UIView
@end
@implementation GMPanel
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0.025 alpha:0.96];
        self.layer.cornerRadius = 18;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithRed:0.25 green:1 blue:0.65 alpha:0.28].CGColor;
        self.layer.shadowColor = UIColor.blackColor.CGColor;
        self.layer.shadowOpacity = 0.55;
        self.layer.shadowRadius = 20;
    }
    return self;
}
@end

@interface GMCrosshairView : UIView
@end
@implementation GMCrosshairView
- (void)drawRect:(CGRect)rect {
    UIColor *color = [UIColor colorWithRed:0.25 green:1 blue:0.65 alpha:0.9];
    [color setStroke];
    UIBezierPath *path = [UIBezierPath bezierPath];
    path.lineWidth = 1.5;
    CGPoint c = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGFloat gap = 4, length = 10;
    [path moveToPoint:CGPointMake(c.x - gap - length, c.y)];
    [path addLineToPoint:CGPointMake(c.x - gap, c.y)];
    [path moveToPoint:CGPointMake(c.x + gap, c.y)];
    [path addLineToPoint:CGPointMake(c.x + gap + length, c.y)];
    [path moveToPoint:CGPointMake(c.x, c.y - gap - length)];
    [path addLineToPoint:CGPointMake(c.x, c.y - gap)];
    [path moveToPoint:CGPointMake(c.x, c.y + gap)];
    [path addLineToPoint:CGPointMake(c.x, c.y + gap + length)];
    [path stroke];
    [color setFill];
    [[UIBezierPath bezierPathWithArcCenter:c radius:1.5 startAngle:0 endAngle:M_PI * 2 clockwise:YES] fill];
}
@end

@interface GMMenu : NSObject
@property (nonatomic, strong) UIWindow *buttonWindow;
@property (nonatomic, strong) UIWindow *menuWindow;
@property (nonatomic, strong) UIWindow *crossWindow;
@property (nonatomic, strong) UIWindow *espWindow;
@property (nonatomic, strong) GMESPView *espView;
@property (nonatomic, strong) UIButton *orb;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UILabel *fpsLabel;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, assign) CFTimeInterval lastFrame;
@property (nonatomic, assign) NSUInteger frameCount;
@property (nonatomic, assign) BOOL open;
@property (nonatomic, assign) BOOL stealth;
+ (instancetype)shared;
- (void)attach;
- (BOOL)isOwnWindow:(UIWindow *)window;
- (void)refresh;
@end

@implementation GMMenu
+ (instancetype)shared {
    static GMMenu *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [GMMenu new]; });
    return instance;
}

- (UIWindowScene *)activeScene {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:UIWindowScene.class]) return (UIWindowScene *)scene;
        }
    }
    return nil;
}

- (UIWindow *)makeWindow:(CGRect)frame level:(UIWindowLevel)level {
    UIWindowScene *scene = self.activeScene;
    UIWindow *window;
    if (@available(iOS 13.0, *)) {
        if (!scene) return nil;
        window = [[UIWindow alloc] initWithWindowScene:scene];
        window.frame = frame;
    } else window = [[UIWindow alloc] initWithFrame:frame];
    window.windowLevel = level;
    window.backgroundColor = UIColor.clearColor;
    window.rootViewController = [UIViewController new];
    window.rootViewController.view.backgroundColor = UIColor.clearColor;
    window.hidden = NO;
    return window;
}

- (void)attach {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self attach]; }); return; }
    if (self.orb || !self.activeScene) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults registerDefaults:@{kEnabled: @YES, kStrength: @2.5, kSmooth: @0.35}];
    self.buttonWindow = [self makeWindow:CGRectMake(24, 100, 52, 52) level:UIWindowLevelAlert + 3];
    self.menuWindow = [self makeWindow:UIScreen.mainScreen.bounds level:UIWindowLevelAlert + 2];
    self.crossWindow = [self makeWindow:CGRectMake(0, 0, 44, 44) level:UIWindowLevelAlert + 1];
    self.espWindow = [self makeWindow:UIScreen.mainScreen.bounds level:UIWindowLevelAlert];
    if (!self.buttonWindow || !self.menuWindow || !self.crossWindow || !self.espWindow) return;
    self.menuWindow.rootViewController.view.userInteractionEnabled = NO;
    self.crossWindow.userInteractionEnabled = NO;
    self.espWindow.userInteractionEnabled = NO;
    GMCrosshairView *cross = [[GMCrosshairView alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
    cross.backgroundColor = UIColor.clearColor;
    cross.userInteractionEnabled = NO;
    [self.crossWindow.rootViewController.view addSubview:cross];
    self.espView = [[GMESPView alloc] initWithFrame:self.espWindow.bounds];
    self.espView.backgroundColor = UIColor.clearColor;
    self.espView.opaque = NO;
    self.espView.userInteractionEnabled = NO;
    self.espView.contentMode = UIViewContentModeRedraw;
    [self.espWindow.rootViewController.view addSubview:self.espView];
    self.orb = [UIButton buttonWithType:UIButtonTypeCustom];
    self.orb.frame = self.buttonWindow.bounds;
    self.orb.backgroundColor = [UIColor colorWithWhite:0.025 alpha:0.96];
    [self.orb setTitle:@"G" forState:UIControlStateNormal];
    self.orb.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:24 weight:UIFontWeightBold];
    [self.orb setTitleColor:[UIColor colorWithRed:0.25 green:1 blue:0.65 alpha:1] forState:UIControlStateNormal];
    self.orb.layer.cornerRadius = 26;
    self.orb.layer.borderWidth = 1;
    self.orb.layer.borderColor = [UIColor colorWithRed:0.25 green:1 blue:0.65 alpha:0.65].CGColor;
    [self.orb addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.orb addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleStealth:)];
    press.minimumPressDuration = 1.2;
    [self.orb addGestureRecognizer:press];
    [self.buttonWindow.rootViewController.view addSubview:self.orb];
    self.panel = [[GMPanel alloc] initWithFrame:CGRectMake(0, 0, 294, 532)];
    self.panel.center = CGPointMake(CGRectGetMidX(self.menuWindow.bounds), CGRectGetMidY(self.menuWindow.bounds));
    [self.menuWindow.rootViewController.view addSubview:self.panel];
    [self buildPanel];
    self.menuWindow.hidden = YES;
    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    self.stealth = [defaults boolForKey:kStealth];
    [self refresh];
    [GMVision.shared start];
}

- (UILabel *)label:(NSString *)text frame:(CGRect)frame size:(CGFloat)size {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.text = text;
    label.textColor = [UIColor colorWithWhite:0.88 alpha:1];
    label.font = [UIFont systemFontOfSize:size weight:UIFontWeightMedium];
    [self.panel addSubview:label];
    return label;
}

- (UISwitch *)switchAt:(CGFloat)y action:(SEL)action on:(BOOL)on {
    UISwitch *item = [[UISwitch alloc] initWithFrame:CGRectMake(224, y - 6, 50, 30)];
    item.onTintColor = [UIColor colorWithRed:0.15 green:0.8 blue:0.5 alpha:1];
    item.on = on;
    [item addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [self.panel addSubview:item];
    return item;
}

- (UISlider *)slider:(NSString *)key y:(CGFloat)y min:(CGFloat)min max:(CGFloat)max action:(SEL)action {
    UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(18, y, 258, 25)];
    slider.minimumValue = min;
    slider.maximumValue = max;
    slider.value = [NSUserDefaults.standardUserDefaults floatForKey:key];
    slider.minimumTrackTintColor = [UIColor colorWithRed:0.25 green:1 blue:0.65 alpha:1];
    [slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    [self.panel addSubview:slider];
    return slider;
}

- (void)buildPanel {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    UILabel *title = [self label:@"GH0ST  //  VISION" frame:CGRectMake(18, 16, 200, 30) size:20];
    title.font = [UIFont monospacedDigitSystemFontOfSize:20 weight:UIFontWeightBold];
    title.textColor = [UIColor colorWithRed:0.25 green:1 blue:0.65 alpha:1];
    self.fpsLabel = [self label:@"-- FPS" frame:CGRectMake(207, 18, 70, 25) size:12];
    self.fpsLabel.textAlignment = NSTextAlignmentRight;
    [self label:@"INPUT  ·  OVERLAY  ·  VISION" frame:CGRectMake(18, 47, 250, 20) size:10].textColor = UIColor.grayColor;
    [self switchAt:81 action:@selector(toggleCrosshair:) on:[defaults boolForKey:kEnabled]];
    [self switchAt:118 action:@selector(toggleRapid:) on:[defaults boolForKey:kRapid]];
    [self switchAt:155 action:@selector(toggleRecoil:) on:[defaults boolForKey:kRecoil]];
    [self switchAt:192 action:@selector(toggleESP:) on:[defaults boolForKey:kESP]];
    [self switchAt:229 action:@selector(toggleAimbot:) on:[defaults boolForKey:kAimbot]];
    [self label:@"Mira superpuesta" frame:CGRectMake(18, 76, 200, 32) size:15];
    [self label:@"Fuego rápido" frame:CGRectMake(18, 113, 200, 32) size:15];
    [self label:@"Anti-retroceso" frame:CGRectMake(18, 150, 200, 32) size:15];
    [self label:@"ESP + último contacto" frame:CGRectMake(18, 187, 200, 32) size:15];
    [self label:@"Aimbot al arrastrar" frame:CGRectMake(18, 224, 200, 32) size:15];
    [self label:@"COMPENSACIÓN VERTICAL" frame:CGRectMake(18, 271, 250, 18) size:10].textColor = UIColor.grayColor;
    [self slider:kStrength y:291 min:0.5 max:8 action:@selector(strengthChanged:)];
    [self label:@"SUAVE                                      FUERTE" frame:CGRectMake(18, 315, 258, 18) size:9].textColor = UIColor.grayColor;
    [self label:@"AIMBOT  ·  SUAVIDAD" frame:CGRectMake(18, 345, 250, 18) size:10].textColor = UIColor.grayColor;
    [self slider:kSmooth y:365 min:0.08 max:1 action:@selector(smoothChanged:)];
    [self label:@"RÁPIDO                                    LENTO" frame:CGRectMake(18, 389, 258, 18) size:9].textColor = UIColor.grayColor;
    [self label:@"FOV 180 px  ·  seguimiento 2.5 s" frame:CGRectMake(18, 419, 258, 20) size:11].textColor = UIColor.grayColor;
    UIButton *hide = [UIButton buttonWithType:UIButtonTypeSystem];
    hide.frame = CGRectMake(18, 466, 258, 42);
    hide.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    hide.layer.cornerRadius = 11;
    [hide setTitle:@"OCULTAR  ·  MANTÉN G PARA MOSTRAR" forState:UIControlStateNormal];
    [hide setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    hide.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    [hide addTarget:self action:@selector(stealthOn) forControlEvents:UIControlEventTouchUpInside];
    [self.panel addSubview:hide];
}

- (BOOL)isOwnWindow:(UIWindow *)window {
    return window && (window == self.buttonWindow || window == self.menuWindow || window == self.crossWindow || window == self.espWindow);
}

- (void)toggleMenu {
    self.open = !self.open;
    self.menuWindow.hidden = !self.open;
    self.menuWindow.rootViewController.view.userInteractionEnabled = self.open;
    if (self.open) {
        self.panel.alpha = 0;
        self.panel.transform = CGAffineTransformMakeScale(0.94, 0.94);
        [UIView animateWithDuration:0.18 animations:^{ self.panel.alpha = 1; self.panel.transform = CGAffineTransformIdentity; }];
    }
}

- (void)drag:(UIPanGestureRecognizer *)pan {
    CGPoint point = [pan locationInView:nil];
    CGSize size = self.buttonWindow.bounds.size;
    CGRect bounds = self.buttonWindow.windowScene.screen.bounds;
    self.buttonWindow.center = CGPointMake(GMClamp(point.x, size.width / 2, bounds.size.width - size.width / 2), GMClamp(point.y, size.height / 2, bounds.size.height - size.height / 2));
}

- (void)toggleStealth:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    self.stealth = !self.stealth;
    [NSUserDefaults.standardUserDefaults setBool:self.stealth forKey:kStealth];
    [self refresh];
    AudioServicesPlaySystemSound(1519);
}

- (void)stealthOn {
    self.open = NO;
    self.stealth = YES;
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:kStealth];
    [self refresh];
}

- (void)refresh {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.buttonWindow.alpha = self.stealth ? 0.13 : 1.0;
    self.menuWindow.hidden = !self.open;
    self.crossWindow.hidden = ![defaults boolForKey:kEnabled];
    self.espWindow.hidden = ![defaults boolForKey:kESP];
}

- (void)layoutOverlay {
    CGRect bounds = self.buttonWindow.windowScene.coordinateSpace.bounds;
    self.menuWindow.frame = bounds;
    self.menuWindow.rootViewController.view.frame = bounds;
    self.panel.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    self.crossWindow.frame = CGRectMake(CGRectGetMidX(bounds) - 22, CGRectGetMidY(bounds) - 22, 44, 44);
    self.espWindow.frame = bounds;
    self.espWindow.rootViewController.view.frame = bounds;
    self.espView.frame = bounds;
    [self.espView setNeedsDisplay];
}

- (void)tick:(CADisplayLink *)link {
    if (self.lastFrame == 0) { self.lastFrame = link.timestamp; return; }
    self.frameCount++;
    CFTimeInterval elapsed = link.timestamp - self.lastFrame;
    if (elapsed >= 0.5) {
        self.fpsLabel.text = [NSString stringWithFormat:@"%lu FPS", (unsigned long)llround(self.frameCount / elapsed)];
        self.frameCount = 0;
        self.lastFrame = link.timestamp;
        [self layoutOverlay];
    }
    if (!self.espWindow.hidden) [self.espView setNeedsDisplay];
}

- (void)toggleCrosshair:(UISwitch *)item { [NSUserDefaults.standardUserDefaults setBool:item.on forKey:kEnabled]; [self refresh]; }
- (void)toggleRapid:(UISwitch *)item { [NSUserDefaults.standardUserDefaults setBool:item.on forKey:kRapid]; }
- (void)toggleRecoil:(UISwitch *)item { [NSUserDefaults.standardUserDefaults setBool:item.on forKey:kRecoil]; }
- (void)toggleESP:(UISwitch *)item { [NSUserDefaults.standardUserDefaults setBool:item.on forKey:kESP]; [self refresh]; }
- (void)toggleAimbot:(UISwitch *)item { [NSUserDefaults.standardUserDefaults setBool:item.on forKey:kAimbot]; }
- (void)strengthChanged:(UISlider *)slider { [NSUserDefaults.standardUserDefaults setFloat:slider.value forKey:kStrength]; }
- (void)smoothChanged:(UISlider *)slider { [NSUserDefaults.standardUserDefaults setFloat:slider.value forKey:kSmooth]; }
@end

static NSMutableDictionary<NSValue *, NSNumber *> *gmTouchStarts;
static NSMutableDictionary<NSValue *, NSValue *> *gmTouchPrevious;
static BOOL gmReplaying;

%hook UITouch
- (CGPoint)locationInView:(UIView *)view {
    CGPoint point = %orig;
    GMMenu *menu = GMMenu.shared;
    if ([menu isOwnWindow:self.window]) return point;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSValue *key = [NSValue valueWithNonretainedObject:self];
    if (!gmTouchStarts) { gmTouchStarts = [NSMutableDictionary new]; gmTouchPrevious = [NSMutableDictionary new]; }
    if (self.phase == UITouchPhaseBegan) {
        gmTouchStarts[key] = @(self.timestamp);
        gmTouchPrevious[key] = [NSValue valueWithCGPoint:point];
        return point;
    }
    if (self.phase == UITouchPhaseEnded || self.phase == UITouchPhaseCancelled) {
        [gmTouchStarts removeObjectForKey:key];
        [gmTouchPrevious removeObjectForKey:key];
        return point;
    }
    NSValue *previousValue = gmTouchPrevious[key];
    CGPoint previous = previousValue ? previousValue.CGPointValue : point;
    CGFloat dx = point.x - previous.x;
    CGFloat dy = point.y - previous.y;
    if ([defaults boolForKey:kAimbot] && hypot(dx, dy) > 0.05) {
        GMTarget *best = nil;
        CGFloat bestDistance = 180;
        CGPoint crosshair = CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds));
        for (GMTarget *target in GMVision.shared.snapshot) {
            CGPoint head = CGPointMake(CGRectGetMidX(target.box), CGRectGetMinY(target.box) + target.box.size.height * 0.16);
            CGFloat distance = hypot(head.x - crosshair.x, head.y - crosshair.y);
            if (distance < bestDistance) { best = target; bestDistance = distance; }
        }
        if (best) {
            CGPoint head = CGPointMake(CGRectGetMidX(best.box), CGRectGetMinY(best.box) + best.box.size.height * 0.16);
            CGFloat smooth = GMClamp([defaults floatForKey:kSmooth], 0.08, 1);
            dx += (crosshair.x - head.x) * smooth;
            dy += (crosshair.y - head.y) * smooth;
        }
    }
    if ([defaults boolForKey:kRecoil]) {
        NSNumber *start = gmTouchStarts[key];
        if (start) {
            NSTimeInterval held = MAX(0, self.timestamp - start.doubleValue);
            dy += MIN(held * 7.0, 4.0) * [defaults floatForKey:kStrength];
        }
    }
    point = CGPointMake(previous.x + dx, previous.y + dy);
    gmTouchPrevious[key] = [NSValue valueWithCGPoint:point];
    return point;
}
%end

%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    GMMenu *menu = GMMenu.shared;
    if (gmReplaying || ![NSUserDefaults.standardUserDefaults boolForKey:kRapid] || event.type != UIEventTypeTouches) { %orig; return; }
    NSMutableArray<UITouch *> *ending = [NSMutableArray new];
    for (UITouch *touch in event.allTouches) {
        if (touch.phase == UITouchPhaseEnded && ![menu isOwnWindow:touch.window]) [ending addObject:touch];
    }
    %orig;
    if (!ending.count) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        gmReplaying = YES;
        @try {
            for (UITouch *touch in ending) {
                for (NSUInteger i = 0; i < 5; i++) {
                    [touch setValue:@(UITouchPhaseBegan) forKey:@"phase"];
                    [touch setValue:@(CACurrentMediaTime()) forKey:@"timestamp"];
                    [self sendEvent:event];
                    [touch setValue:@(UITouchPhaseEnded) forKey:@"phase"];
                    [touch setValue:@(CACurrentMediaTime()) forKey:@"timestamp"];
                    [self sendEvent:event];
                }
            }
        } @catch (__unused NSException *exception) {
        } @finally { gmReplaying = NO; }
    });
}
%end

static void gmStart(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [GMMenu.shared attach];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [GMMenu.shared attach]; });
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [GMMenu.shared attach]; }];
    });
}

%ctor {
    @autoreleasepool {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
        if ([bundle isEqualToString:@"com.dts.freefireth"] || [bundle isEqualToString:@"com.dts.freefiremax"]) gmStart();
    }
}
