// WAMods - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.

// WAMods - WhatsApp mods for iOS 15, 16 and 17 (Dopamine rootless and RootHide).
// Orbit's WhatsApp section, moved here for good in Orbit 2.7.5 (WhatsApp changes often; fixes here don't bump Orbit).
// Settings: Settings > WAMods (domain com.stefanncm.wamods).
// SpringBoard only copies the settings to <jbroot>/var/mobile/Library/Preferences/com.stefanncm.wamods.plist,
// where WhatsApp (sandboxed) can read them. All the hooks run inside WhatsApp.
// Log lines start with [WAMods] (Console app); WhatsApp also writes WAMods.txt to its tmp folder.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <substrate.h>
#import <dlfcn.h>

#ifndef WAMODS_VERSION
#define WAMODS_VERSION "dev"
#endif

#pragma mark - Prefs

#define WAM_DOMAIN CFSTR("com.stefanncm.wamods")
static NSDictionary *gPrefs;
static BOOL gIsSpringBoard;

// Folder of the jailbreak root, worked out from where this dylib was loaded from:
//   RootHide: .../.jbroot-XXXX/usr/lib/TweakInject/WAMods.dylib -> .../.jbroot-XXXX
//   rootless: /var/jb/usr/lib/TweakInject/WAMods.dylib           -> /var/jb
static NSString *JBRoot(void) {
    static NSString *root;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        NSString *dylib = (dladdr((const void *)&JBRoot, &info) && info.dli_fname) ? @(info.dli_fname) : nil;
        NSRange r = [dylib rangeOfString:@"/.jbroot-"];
        if (dylib && r.location != NSNotFound) {
            NSRange end = [dylib rangeOfString:@"/" options:0 range:NSMakeRange(r.location + 1, dylib.length - r.location - 1)];
            root = end.location != NSNotFound ? [dylib substringToIndex:end.location] : dylib;
            return;
        }
        for (NSString *marker in @[@"/usr/lib/TweakInject/", @"/Library/MobileSubstrate/", @"/usr/lib/"]) {
            NSRange m = [dylib rangeOfString:marker];
            if (dylib && m.location != NSNotFound) { root = [dylib substringToIndex:m.location]; break; }
        }
        if (!root.length && [[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"]) root = @"/var/jb";
        if (!root) root = @"";
    });
    return root;
}
static NSString *MirrorPath(void) {
    NSString *root = JBRoot();
    // never without a jbroot: that path would be the real settings file itself
    return root.length ? [root stringByAppendingPathComponent:@"var/mobile/Library/Preferences/com.stefanncm.wamods.plist"] : nil;
}

static void LoadPrefs(void) {
    CFPreferencesAppSynchronize(WAM_DOMAIN);
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    CFArrayRef keys = CFPreferencesCopyKeyList(WAM_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFDictionaryRef vals = CFPreferencesCopyMultiple(keys, WAM_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        if (vals) { [d addEntriesFromDictionary:(__bridge NSDictionary *)vals]; CFRelease(vals); }
        CFRelease(keys);
    }
    if (d.count == 0) {
        NSDictionary *f = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.stefanncm.wamods.plist"];
        if (f) [d addEntriesFromDictionary:f];
    }
    if (gIsSpringBoard && !d[@"migratedFromOrbit"]) {
        // first run: take over the WhatsApp choices made in Orbit (its WhatsApp page moved here in Orbit 2.7.5)
        CFStringRef orbit = CFSTR("com.stefanncm.orbit");
        CFPreferencesAppSynchronize(orbit);
        NSUInteger n = 0;
        for (NSString *k in @[@"hideWAUpdatesTab", @"hideWACommunitiesTab", @"hideWAMetaAI", @"hideWAAIButton", @"waTabOrder"]) {
            if (d[k]) continue;   // already chosen in WAMods
            id v = (__bridge_transfer id)CFPreferencesCopyValue((__bridge CFStringRef)k, orbit, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
            if (!v) continue;
            CFPreferencesSetValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)v, WAM_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
            d[k] = v; n++;
        }
        CFPreferencesSetValue(CFSTR("migratedFromOrbit"), kCFBooleanTrue, WAM_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesSynchronize(WAM_DOMAIN, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        d[@"migratedFromOrbit"] = @YES;
        NSLog(@"[WAMods] took over %lu WhatsApp settings from Orbit", (unsigned long)n);
    }
    NSString *mirror = MirrorPath();
    if (gIsSpringBoard) {
        // SpringBoard can read the real prefs; copy them where WhatsApp can read them.
        if (mirror) {
            [[NSFileManager defaultManager] createDirectoryAtPath:mirror.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [d writeToFile:mirror atomically:YES];
        }
    } else if (mirror) {
        NSDictionary *m = [NSDictionary dictionaryWithContentsOfFile:mirror];
        if (m.count) [d setDictionary:m];
    }
    // Master switch (WAMods -> Enabled): when off, every mod reads as off, but the choices stay saved.
    id master = d[@"tweakEnabled"];
    if ([master respondsToSelector:@selector(boolValue)] && ![master boolValue]) d = [@{@"tweakEnabled": @NO} mutableCopy];
    gPrefs = [d copy];
}

static BOOL B(NSString *k) { id v = gPrefs[k]; return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO; }

#pragma mark - Report / helpers

static NSMutableString *gReport;
static void Log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[WAMods] %@", line);
    @synchronized (gReport) { [gReport appendFormat:@"%@\n", line]; }
}
static void WriteReport(void) {
    @synchronized (gReport) {
        [gReport writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"WAMods.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

static BOOL Hook(const char *cls, SEL sel, IMP imp, IMP *orig) {
    Class c = objc_getClass(cls);
    if (!c) { Log(@"MISSING class %s", cls); return NO; }
    if (!class_getInstanceMethod(c, sel)) { Log(@"MISSING -[%s %s]", cls, sel_getName(sel)); return NO; }
    MSHookMessageEx(c, sel, imp, orig);
    Log(@"hooked -[%s %s]", cls, sel_getName(sel));
    return YES;
}

static UIViewController *TopViewController(void) {
    UIWindow *win = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
        if ([sc isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)sc).windows) if (w.isKeyWindow) win = w;
    UIViewController *vc = win.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

#pragma mark - Tabs and floating AI buttons

// WhatsApp prefixes its texts with invisible direction marks (U+200E etc.): strip them before comparing.
static NSString *WAClean(NSString *t) {
    if (![t isKindOfClass:NSString.class]) return @"";
    static NSCharacterSet *marks;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *m = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
        [m addCharactersInString:@"\u200E\u200F\u202A\u202B\u202C\u202D\u202E\u2066\u2067\u2068\u2069\uFEFF"];
        marks = m;
    });
    return [[t componentsSeparatedByCharactersInSet:marks] componentsJoinedByString:@""];
}
static BOOL WAContains(NSString *hay, NSString *needle) {
    return [WAClean(hay) rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound;
}
static BOOL WATabMatches(UIViewController *vc, NSArray<NSString *> *titles, NSString *classHint) {
    NSString *t = vc.tabBarItem.title ?: vc.title;
    UIViewController *top = [vc isKindOfClass:UINavigationController.class] ? ((UINavigationController *)vc).viewControllers.firstObject : nil;
    NSString *cls = [NSString stringWithFormat:@"%@ %@", NSStringFromClass(vc.class), top ? NSStringFromClass(top.class) : @""];
    for (NSString *x in titles) if (WAContains(t, x) || WAContains(vc.tabBarItem.accessibilityIdentifier, x)) return YES;
    return classHint && [cls rangeOfString:classHint options:NSCaseInsensitiveSearch].location != NSNotFound;
}
static NSArray *WAFilterTabs(NSArray *vcs) {
    NSMutableArray *keep = [NSMutableArray array];
    for (UIViewController *vc in vcs) {
        if (B(@"hideWAUpdatesTab") && WATabMatches(vc, @[@"Updates", @"Status"], @"Status")) continue;
        if (B(@"hideWACommunitiesTab") && WATabMatches(vc, @[@"Communities"], @"Communit")) continue;
        [keep addObject:vc];
    }
    return keep.count ? keep : vcs;   // never leave WhatsApp without tabs
}
// Tab order chosen in WAMods -> Tab Order (waTabOrder: chats, updates, communities, calls, you)
static NSString *WATabKeyFor(NSString *title, NSString *ident, NSString *label, NSString *cls) {
    NSString *all = [NSString stringWithFormat:@"%@ %@ %@ %@", WAClean(title), WAClean(ident), WAClean(label), cls ?: @""];
    if ([all rangeOfString:@"Communit" options:NSCaseInsensitiveSearch].location != NSNotFound) return @"communities";
    if ([all rangeOfString:@"Updates" options:NSCaseInsensitiveSearch].location != NSNotFound
     || [all rangeOfString:@"Status" options:NSCaseInsensitiveSearch].location != NSNotFound) return @"updates";
    if ([all rangeOfString:@"Calls" options:NSCaseInsensitiveSearch].location != NSNotFound) return @"calls";
    if ([all rangeOfString:@"Chats" options:NSCaseInsensitiveSearch].location != NSNotFound) return @"chats";
    if ([all rangeOfString:@"Settings" options:NSCaseInsensitiveSearch].location != NSNotFound
     || [WAClean(title) caseInsensitiveCompare:@"You"] == NSOrderedSame) return @"you";
    return nil;
}
static NSArray *WAOrdered(NSArray *objs, NSString *(^keyOf)(id)) {
    NSArray *order = gPrefs[@"waTabOrder"];
    if (![order isKindOfClass:NSArray.class] || !order.count || objs.count < 2) return objs;
    NSMutableArray *withIdx = [NSMutableArray array];
    [objs enumerateObjectsUsingBlock:^(id o, NSUInteger i, BOOL *stop) {
        NSString *k = keyOf(o);
        NSUInteger pos = k ? [order indexOfObject:k] : NSNotFound;
        [withIdx addObject:@[@(pos == NSNotFound ? 1000 + i : pos), @(i), o]];
    }];
    [withIdx sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        NSComparisonResult r = [a[0] compare:b[0]];
        return r != NSOrderedSame ? r : [a[1] compare:b[1]];
    }];
    NSMutableArray *out = [NSMutableArray array];
    for (NSArray *e in withIdx) [out addObject:e[2]];
    return out;
}
static NSArray *WAOrderVCs(NSArray *vcs) {
    return WAOrdered(vcs, ^NSString *(UIViewController *vc) {
        UIViewController *top = [vc isKindOfClass:UINavigationController.class] ? ((UINavigationController *)vc).viewControllers.firstObject : nil;
        NSString *cls = [NSString stringWithFormat:@"%@ %@", NSStringFromClass(vc.class), top ? NSStringFromClass(top.class) : @""];
        return WATabKeyFor(vc.tabBarItem.title ?: vc.title, vc.tabBarItem.accessibilityIdentifier, vc.tabBarItem.accessibilityLabel, cls);
    });
}
static NSArray *WAOrderItems(NSArray *items) {
    return WAOrdered(items, ^NSString *(UITabBarItem *it) {
        return WATabKeyFor(it.title, it.accessibilityIdentifier, it.accessibilityLabel, nil);
    });
}
static void (*orig_waSetVCs)(UITabBarController *, SEL, NSArray *, BOOL);
static void new_waSetVCs(UITabBarController *self, SEL _cmd, NSArray *vcs, BOOL animated) {
    orig_waSetVCs(self, _cmd, WAOrderVCs(WAFilterTabs(vcs)), animated);
}
static void (*orig_waSetVCs1)(UITabBarController *, SEL, NSArray *);
static void new_waSetVCs1(UITabBarController *self, SEL _cmd, NSArray *vcs) {
    orig_waSetVCs1(self, _cmd, WAOrderVCs(WAFilterTabs(vcs)));
}

// Floating AI buttons: WAAIFloatingActionButton.FloatingActionButtonView (both buttons use this class).
// "Muse" (AI character) has a MuseFABAvatarFramesView inside / label "Meet Muse..."; the purple one is "Meta AI".
static BOOL WAHasSubviewClass(UIView *v, NSString *part, int depth) {
    if (depth > 3) return NO;
    for (UIView *sv in v.subviews) {
        if ([NSStringFromClass(sv.class) containsString:part]) return YES;
        if (WAHasSubviewClass(sv, part, depth + 1)) return YES;
    }
    return NO;
}
static BOOL WAIsMuse(UIView *v) {
    NSString *label = v.accessibilityLabel ?: @"";
    return WAHasSubviewClass(v, @"Muse", 0) || [label rangeOfString:@"Muse" options:NSCaseInsensitiveSearch].location != NSNotFound;
}
static BOOL WAShouldHideFAB(UIView *v) {
    if (WAIsMuse(v)) return B(@"hideWAAIButton");
    NSString *d = [NSString stringWithFormat:@"%@ %@", v.accessibilityLabel ?: @"", v.accessibilityIdentifier ?: @""];
    BOOL meta = [d rangeOfString:@"Meta AI" options:NSCaseInsensitiveSearch].location != NSNotFound
             || [d rangeOfString:@"MetaAI" options:NSCaseInsensitiveSearch].location != NSNotFound;
    return meta && B(@"hideWAMetaAI");
}
static void WAHide(UIView *v) {
    if (!v.hidden) v.hidden = YES;
    if (v.alpha != 0) v.alpha = 0;
    if (v.userInteractionEnabled) v.userInteractionEnabled = NO;
}
static void HookWAFABClass(Class c) {
    // layoutSubviews and didMoveToWindow: re-check every time (the names are set after the view appears)
    for (NSString *selName in @[@"layoutSubviews", @"didMoveToWindow"]) {
        SEL sel = NSSelectorFromString(selName);
        IMP *slot = calloc(1, sizeof(IMP));
        IMP imp = imp_implementationWithBlock(^(UIView *self) {
            ((void (*)(id, SEL))*slot)(self, sel);
            if (WAShouldHideFAB(self)) WAHide(self);
        });
        MSHookMessageEx(c, sel, imp, slot);
    }
    // WhatsApp animates these buttons in and out: keep hidden ones hidden
    SEL setHidden = @selector(setHidden:);
    IMP *hslot = calloc(1, sizeof(IMP));
    IMP himp = imp_implementationWithBlock(^(UIView *self, BOOL h) {
        ((void (*)(id, SEL, BOOL))*hslot)(self, setHidden, (h || WAShouldHideFAB(self)));
    });
    MSHookMessageEx(c, setHidden, himp, hslot);
    SEL setAlpha = @selector(setAlpha:);
    IMP *aslot = calloc(1, sizeof(IMP));
    IMP aimp = imp_implementationWithBlock(^(UIView *self, CGFloat al) {
        ((void (*)(id, SEL, CGFloat))*aslot)(self, setAlpha, WAShouldHideFAB(self) ? 0 : al);
    });
    MSHookMessageEx(c, setAlpha, aimp, aslot);
    Log(@"hooked %@ (WhatsApp AI buttons)", NSStringFromClass(c));
}
static void TryHookWA(void) {
    static BOOL fabDone;
    if (!fabDone) {
        Class c = objc_getClass("WAAIFloatingActionButton.FloatingActionButtonView");
        if (c) { HookWAFABClass(c); fabDone = YES; }
    }
}
static void WAImageAdded(const struct mach_header *mh, intptr_t slide) {
    Dl_info info;
    if (!dladdr(mh, &info) || !info.dli_fname || !strstr(info.dli_fname, "WhatsApp")) return;
    dispatch_async(dispatch_get_main_queue(), ^{ TryHookWA(); });
}

// Tab bar fallback: drop the Updates / Communities buttons from the tab bar itself
static NSArray *WAFilterTabItems(NSArray *items) {
    NSMutableArray *keep = [NSMutableArray array];
    for (UITabBarItem *it in items) {
        BOOL updates = WAContains(it.title, @"Updates") || WAContains(it.accessibilityIdentifier, @"Updates") || WAContains(it.accessibilityLabel, @"Updates");
        BOOL comm = WAContains(it.title, @"Communities") || WAContains(it.accessibilityIdentifier, @"Communit") || WAContains(it.accessibilityLabel, @"Communities");
        if ((updates && B(@"hideWAUpdatesTab")) || (comm && B(@"hideWACommunitiesTab"))) continue;
        [keep addObject:it];
    }
    return keep.count ? keep : items;
}
static void (*orig_waTabBarSetItems)(UITabBar *, SEL, NSArray *, BOOL);
static void new_waTabBarSetItems(UITabBar *self, SEL _cmd, NSArray *items, BOOL animated) {
    orig_waTabBarSetItems(self, _cmd, WAOrderItems(WAFilterTabItems(items)), animated);
}

#pragma mark - Status in Chats (the stacked avatars in the title and the Status row you pull down)

// Found with Find WhatsApp Buttons (WhatsApp 26.x, Dec 2026):
//   title:     WAChatListStatusHeaderPlugin.ChatListStatusPogsTitleView (in the navigation bar, instead of "Chats")
//              WAChatListStatusHeaderPlugin.FlyoverPogView (the avatar that flies between the title and the row)
//   the row:   WAChatListHeaderUI.WAChatListTableHeaderWrapperView (the table header)
//                WAChatListHeaderUI.WAChatListExpandableHeaderContainerView (the part that opens when you pull)
//                  WAChatListStatusHeaderPlugin.StatusTilesContainerView
//                WAChatListVCStrict.WAChatListSearchBarHeaderView (the search bar, stays)
static NSMutableArray<NSString *> *gWASeen;   // Status-related classes seen, for Find WhatsApp Buttons
static void WARemember(NSString *n) {
    if (!gWASeen) gWASeen = [NSMutableArray array];
    if (![gWASeen containsObject:n] && gWASeen.count < 80) [gWASeen addObject:n];
}
static UIView *WAAncestor(UIView *v, NSString *clsName) {
    Class c = objc_getClass(clsName.UTF8String);
    for (UIView *p = v.superview; c && p; p = p.superview) if ([p isKindOfClass:c]) return p;
    return nil;
}

// What WhatsApp wanted for a view we keep hidden (so our "Chats" title can follow its fades)
static const void *kWAWantAlpha = &kWAWantAlpha, *kWAWantHidden = &kWAWantHidden, *kWATitleLabel = &kWATitleLabel;
static BOOL gWASelf;   // our own hide calls: not what WhatsApp wanted
static void WAHideStatus(UIView *v) { gWASelf = YES; WAHide(v); gWASelf = NO; }
static CGFloat WAWantAlpha(UIView *v) { NSNumber *n = objc_getAssociatedObject(v, kWAWantAlpha); return n ? n.doubleValue : 1; }
static BOOL WAWantHidden(UIView *v) { return [objc_getAssociatedObject(v, kWAWantHidden) boolValue]; }

static NSString *WAChatsTitle(void) {
    static NSString *t;
    if (t) return t;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes)
        if ([sc isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)sc).windows) {
                NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
                while (stack.count) {
                    UIView *v = stack.lastObject; [stack removeLastObject];
                    if ([v isKindOfClass:UITabBar.class]) {
                        for (UITabBarItem *it in ((UITabBar *)v).items)
                            if ([it.accessibilityIdentifier isEqualToString:@"TabBarButton_Chats"] && WAClean(it.title).length) return t = WAClean(it.title);
                        continue;
                    }
                    [stack addObjectsFromArray:v.subviews];
                }
            }
    return @"Chats";
}
// Our own "Chats" title in the navigation bar, where the avatars were. It fades with them, so when
// WhatsApp shows its own "Chats" title (pulled open) the two never show at once.
static void WAUpdateTitle(UIView *pogs) {
    UILabel *l = objc_getAssociatedObject(pogs, kWATitleLabel);
    UIView *bar = nil;
    for (UIView *p = pogs.superview; p; p = p.superview) if ([p isKindOfClass:UINavigationBar.class]) { bar = p; break; }
    if (!pogs.window || !bar) { if (l) l.hidden = YES; return; }
    if (!l) {
        l = [UILabel new];
        l.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        l.textColor = UIColor.labelColor;
        l.textAlignment = NSTextAlignmentCenter;
        l.userInteractionEnabled = NO;
        objc_setAssociatedObject(pogs, kWATitleLabel, l, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (l.superview != bar) [bar addSubview:l];
    l.text = WAChatsTitle();
    [l sizeToFit];
    l.center = CGPointMake(CGRectGetMidX(bar.bounds), CGRectGetMidY(bar.bounds));
    l.hidden = WAWantHidden(pogs);
    l.alpha = WAWantAlpha(pogs);
}

// Close the part that opens when you pull down, and resize the table header to just the search bar
static void WACollapseHeader(UIView *tiles) {
    UIView *exp = WAAncestor(tiles, @"WAChatListHeaderUI.WAChatListExpandableHeaderContainerView");
    UIView *target = exp ?: tiles;
    if (!objc_getAssociatedObject(target, @selector(heightAnchor))) {
        target.clipsToBounds = YES;
        NSLayoutConstraint *h = [target.heightAnchor constraintEqualToConstant:0];
        h.priority = UILayoutPriorityRequired - 1;
        h.active = YES;
        objc_setAssociatedObject(target, @selector(heightAnchor), h, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        Log(@"status: closed %@", NSStringFromClass(target.class));
    }
    UIView *wrap = WAAncestor(tiles, @"WAChatListHeaderUI.WAChatListTableHeaderWrapperView");
    UITableView *tv = (UITableView *)WAAncestor(tiles, @"UITableView");
    if (!wrap || ![tv isKindOfClass:UITableView.class] || tv.tableHeaderView != wrap) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [wrap setNeedsLayout]; [wrap layoutIfNeeded];
        CGSize fit = [wrap systemLayoutSizeFittingSize:CGSizeMake(tv.bounds.size.width, 0)
                         withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if (fit.height > 1 && fabs(fit.height - wrap.frame.size.height) > 1) {
            Log(@"status: table header %.0f -> %.0f", wrap.frame.size.height, fit.height);
            CGRect f = wrap.frame; f.size.height = fit.height; wrap.frame = f;
            tv.tableHeaderView = wrap;
        }
    });
}

static BOOL WAIsPogsTitle(UIView *v) { Class c = objc_getClass("WAChatListStatusHeaderPlugin.ChatListStatusPogsTitleView"); return c && [v isKindOfClass:c]; }
static BOOL WAIsTiles(UIView *v) { Class c = objc_getClass("WAChatListStatusHeaderPlugin.StatusTilesContainerView"); return c && [v isKindOfClass:c]; }

static void HookWAStatusClass(Class c) {
    for (NSString *selName in @[@"didMoveToWindow", @"layoutSubviews"]) {
        SEL sel = NSSelectorFromString(selName);
        IMP *slot = calloc(1, sizeof(IMP));
        IMP imp = imp_implementationWithBlock(^(UIView *self) {
            ((void (*)(id, SEL))*slot)(self, sel);
            if (!B(@"hideWAStatusTray")) return;
            WAHideStatus(self);
            if (WAIsPogsTitle(self)) WAUpdateTitle(self);
            if (WAIsTiles(self) && self.window) WACollapseHeader(self);
        });
        MSHookMessageEx(c, sel, imp, slot);
    }
    SEL setHidden = @selector(setHidden:);
    IMP *hslot = calloc(1, sizeof(IMP));
    IMP himp = imp_implementationWithBlock(^(UIView *self, BOOL h) {
        if (!gWASelf) objc_setAssociatedObject(self, kWAWantHidden, @(h), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id, SEL, BOOL))*hslot)(self, setHidden, h || B(@"hideWAStatusTray"));
        if (!gWASelf && WAIsPogsTitle(self) && B(@"hideWAStatusTray")) WAUpdateTitle(self);
    });
    MSHookMessageEx(c, setHidden, himp, hslot);
    SEL setAlpha = @selector(setAlpha:);
    IMP *aslot = calloc(1, sizeof(IMP));
    IMP aimp = imp_implementationWithBlock(^(UIView *self, CGFloat al) {
        if (!gWASelf) objc_setAssociatedObject(self, kWAWantAlpha, @(al), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id, SEL, CGFloat))*aslot)(self, setAlpha, B(@"hideWAStatusTray") ? 0 : al);
        if (!gWASelf && WAIsPogsTitle(self) && B(@"hideWAStatusTray")) WAUpdateTitle(self);
    });
    MSHookMessageEx(c, setAlpha, aimp, aslot);
    Log(@"hooked %@ (Status in Chats)", NSStringFromClass(c));
}
static void TryHookWAStatus(void) {
    static NSMutableSet *done;
    if (!done) done = [NSMutableSet set];
    for (NSString *n in @[@"WAChatListStatusHeaderPlugin.ChatListStatusPogsTitleView",
                          @"WAChatListStatusHeaderPlugin.FlyoverPogView",
                          @"WAChatListStatusHeaderPlugin.StatusTilesContainerView"]) {
        if ([done containsObject:n]) continue;
        Class c = objc_getClass(n.UTF8String);
        if (c) { HookWAStatusClass(c); [done addObject:n]; }
    }
}
static void WAStatusImageAdded(const struct mach_header *mh, intptr_t slide) {
    dispatch_async(dispatch_get_main_queue(), ^{ TryHookWAStatus(); });
}

// Find WhatsApp Buttons: note every Status-related class that appears
static void (*orig_waViewMoved)(UIView *, SEL);
static void new_waViewMoved(UIView *self, SEL _cmd) {
    orig_waViewMoved(self, _cmd);
    if (!self.window) return;
    static NSMutableDictionary<NSString *, NSNumber *> *kind;
    if (!kind) kind = [NSMutableDictionary dictionary];
    NSString *n = NSStringFromClass(self.class);
    NSNumber *k = kind[n];
    if (!k) {
        BOOL st = ([n rangeOfString:@"Status"].location != NSNotFound || [n rangeOfString:@"Story"].location != NSNotFound
                || [n rangeOfString:@"Pog"].location != NSNotFound || [n rangeOfString:@"ChatListHeader"].location != NSNotFound)
               && ![n hasPrefix:@"UI"] && ![n hasPrefix:@"_UI"] && [n rangeOfString:@"StatusBar"].location == NSNotFound;
        k = @(st); kind[n] = k;
    }
    if (k.boolValue) WARemember(n);
}
static void InitStatusTray(void) {
    if (B(@"hideWAStatusTray")) {
        TryHookWAStatus();
        _dyld_register_func_for_add_image(WAStatusImageAdded);
    }
    if (B(@"findWAButtons")) Hook("UIView", @selector(didMoveToWindow), (IMP)new_waViewMoved, (IMP *)&orig_waViewMoved);
}

// Chats screen: the views in the top part of the screen, and the header sizes (for Find WhatsApp Buttons)
static void WATopViews(UIView *v, CGFloat maxY, NSMutableArray *out, NSMutableSet *seen) {
    for (UIView *sv in v.subviews) {
        if (out.count > 50) return;
        CGRect r = [sv convertRect:sv.bounds toView:nil];
        if (r.origin.y > maxY) continue;
        NSString *n = NSStringFromClass(sv.class);
        if (![n hasPrefix:@"UI"] && ![n hasPrefix:@"_UI"] && ![seen containsObject:n] && r.size.width > 20 && r.size.height > 20) {
            [seen addObject:n];
            [out addObject:[NSString stringWithFormat:@"%@ %@%@ a=%.2f", n, NSStringFromCGRect(r), sv.hidden ? @" hidden" : @"", sv.alpha]];
        }
        WATopViews(sv, maxY, out, seen);
    }
}
static UIView *WAFind(UIView *v, Class c) {
    if (!c) return nil;
    if ([v isKindOfClass:c]) return v;
    for (UIView *sv in v.subviews) { UIView *f = WAFind(sv, c); if (f) return f; }
    return nil;
}
static NSString *WAChatsHeaderReport(UIWindow *win) {
    NSMutableArray *top = [NSMutableArray array];
    WATopViews(win, win.bounds.size.height * 0.3, top, [NSMutableSet set]);
    UIView *wrap = WAFind(win, objc_getClass("WAChatListHeaderUI.WAChatListTableHeaderWrapperView"));
    UIView *exp = WAFind(win, objc_getClass("WAChatListHeaderUI.WAChatListExpandableHeaderContainerView"));
    UITableView *tv = (UITableView *)WAAncestor(wrap, @"UITableView");
    NSString *sizes = [NSString stringWithFormat:@"header %@, open part %@, table offset %.1f inset top %.1f, is header %d",
                       wrap ? NSStringFromCGRect(wrap.frame) : @"-", exp ? NSStringFromCGRect(exp.frame) : @"-",
                       tv.contentOffset.y, tv.adjustedContentInset.top, tv.tableHeaderView == wrap];
    return [NSString stringWithFormat:@"%@\n\ntop views:\n%@\n\nstatus classes:\n%@", sizes,
            [top componentsJoinedByString:@"\n"], gWASeen.count ? [gWASeen componentsJoinedByString:@"\n"] : @"(none)"];
}

// "Find WhatsApp Buttons": list button-sized views on the right side of the screen
static void WACollect(UIView *v, NSMutableArray *out, CGFloat W) {
    for (UIView *sv in v.subviews) {
        if (sv.hidden || sv.alpha < 0.05) continue;
        CGRect r = [sv convertRect:sv.bounds toView:nil];
        CGSize sz = r.size;
        if (sz.width >= 30 && sz.height >= 30 && sz.width <= 120 && sz.height <= 120 && r.origin.x > W * 0.55)
            [out addObject:[NSString stringWithFormat:@"%@ %@ | %@ | %@", NSStringFromClass(sv.class), NSStringFromCGRect(r),
                            sv.accessibilityLabel ?: @"-", sv.accessibilityIdentifier ?: @"-"]];
        if (out.count < 60) WACollect(sv, out, W);
    }
}
static void WAShowButtonList(void) {
    UIViewController *top = TopViewController();
    UIWindow *win = top.view.window;
    if (!win) return;
    NSMutableArray *rows = [NSMutableArray array];
    WACollect(win, rows, win.bounds.size.width);
    UIViewController *root = win.rootViewController;
    NSMutableArray *tabs = [NSMutableArray array];
    if ([root isKindOfClass:UITabBarController.class])
        for (UIViewController *vc in ((UITabBarController *)root).viewControllers)
            [tabs addObject:[NSString stringWithFormat:@"%@ (%@)", vc.tabBarItem.title ?: @"-", NSStringFromClass(vc.class)]];
    // tab bar items (wherever the tab bar is)
    NSMutableArray *bars = [NSMutableArray array];
    NSMutableArray *stack = [NSMutableArray arrayWithObject:win];
    while (stack.count && bars.count < 2) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        if ([v isKindOfClass:UITabBar.class]) { [bars addObject:v]; continue; }
        [stack addObjectsFromArray:v.subviews];
    }
    for (UITabBar *bar in bars)
        for (UITabBarItem *it in bar.items)
            [tabs addObject:[NSString stringWithFormat:@"item '%@' id=%@", WAClean(it.title), it.accessibilityIdentifier ?: @"-"]];
    NSString *msg = [NSString stringWithFormat:@"root %@\ntabs: %@\n\n%@\n\n%@", NSStringFromClass(root.class),
                     [tabs componentsJoinedByString:@", "], [rows componentsJoinedByString:@"\n"], WAChatsHeaderReport(win)];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"WAMods: WhatsApp buttons" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Copy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { UIPasteboard.generalPasteboard.string = msg; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [top presentViewController:a animated:YES completion:nil];
}

static void InitWhatsApp(void) {
    if (B(@"hideWAUpdatesTab") || B(@"hideWACommunitiesTab")) {
        Hook("UITabBarController", @selector(setViewControllers:animated:), (IMP)new_waSetVCs, (IMP *)&orig_waSetVCs);
        Hook("UITabBarController", @selector(setViewControllers:), (IMP)new_waSetVCs1, (IMP *)&orig_waSetVCs1);
        Hook("UITabBar", @selector(setItems:animated:), (IMP)new_waTabBarSetItems, (IMP *)&orig_waTabBarSetItems);
    }
    if (B(@"hideWAMetaAI") || B(@"hideWAAIButton")) {
        TryHookWA();
        _dyld_register_func_for_add_image(WAImageAdded);
    }
    if (B(@"hideWAStatusTray") || B(@"findWAButtons")) InitStatusTray();
    if (B(@"findWAButtons"))
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ WAShowButtonList(); });
}

#pragma mark - Init

static void PrefsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    if (gIsSpringBoard) LoadPrefs();   // refresh the copy WhatsApp reads on its next launch
}

__attribute__((constructor)) static void WAModsInit(void) {
    @autoreleasepool {
        if (@available(iOS 15.0, *)) {} else return;
        NSString *bid = NSBundle.mainBundle.bundleIdentifier;
        gIsSpringBoard = [bid isEqualToString:@"com.apple.springboard"];
        if (gIsSpringBoard) {
            // SpringBoard: no hooks, only keeps the settings copy up to date
            LoadPrefs();
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, PrefsChanged,
                                            CFSTR("com.stefanncm.wamods/prefs.changed"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            return;
        }
        if (![bid hasPrefix:@"net.whatsapp."]) return;
        gReport = [NSMutableString string];
        LoadPrefs();
        Log(@"WAMods %s in %@ | iOS %@ | jbroot %@ | %lu prefs", WAMODS_VERSION, bid, UIDevice.currentDevice.systemVersion, JBRoot(), (unsigned long)gPrefs.count);
        InitWhatsApp();
        WriteReport();
    }
}
