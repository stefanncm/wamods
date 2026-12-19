// WAMods - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.

// Settings controller for WAMods.
// Built at runtime as a subclass of PSListController, so the build doesn't need
// the private Preferences framework (Settings has already loaded it).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

#define WAM_DOMAIN CFSTR("com.stefanncm.wamods")

// The bundle this code was loaded from (a runtime-made class would otherwise
// resolve to the Settings app's own bundle, which has no Root.plist).
static NSBundle *WAMBundle(void) {
    static NSBundle *b;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        if (dladdr((const void *)&WAMBundle, &info) && info.dli_fname)
            b = [NSBundle bundleWithPath:@(info.dli_fname).stringByDeletingLastPathComponent];
    });
    return b;
}
static NSBundle *WAM_bundle(id self, SEL _cmd) { return WAMBundle(); }

static id WAM_specifiers(id self, SEL _cmd) {
    id specs = [self valueForKey:@"_specifiers"];
    if (!specs) {
        SEL withBundle = NSSelectorFromString(@"loadSpecifiersFromPlistName:target:bundle:");
        if ([self respondsToSelector:withBundle])
            specs = ((id (*)(id, SEL, id, id, id))objc_msgSend)(self, withBundle, @"Root", self, WAMBundle());
        else
            specs = ((id (*)(id, SEL, id, id))objc_msgSend)(self, NSSelectorFromString(@"loadSpecifiersFromPlistName:target:"), @"Root", self);
        [self setValue:specs forKey:@"_specifiers"];
    }
    return specs;
}

// --- Tab order ---
// Drag-to-reorder list; saved as an array of tab keys under prefKey, picked up by WhatsApp on its next launch.
@interface WAMTabOrderController : UITableViewController
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic, copy) NSArray<NSString *> *keys;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *names;
@property (nonatomic, strong) NSMutableArray<NSString *> *order;
@end
@implementation WAMTabOrderController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Tab Order";
    CFPreferencesAppSynchronize(WAM_DOMAIN);
    NSArray *saved = (__bridge_transfer NSArray *)CFPreferencesCopyAppValue((__bridge CFStringRef)self.prefKey, WAM_DOMAIN);
    NSMutableArray *o = [NSMutableArray array];
    if ([saved isKindOfClass:NSArray.class]) for (id k in saved) if ([self.keys containsObject:k] && ![o containsObject:k]) [o addObject:k];
    for (NSString *k in self.keys) if (![o containsObject:k]) [o addObject:k];
    self.order = o;
    self.tableView.editing = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Reset" style:UIBarButtonItemStylePlain target:self action:@selector(resetOrder)];
}
- (void)notify {
    CFPreferencesAppSynchronize(WAM_DOMAIN);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.stefanncm.wamods/prefs.changed"), NULL, NULL, true);
}
- (void)save { CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey, (__bridge CFArrayRef)self.order, WAM_DOMAIN); [self notify]; }
- (void)resetOrder {
    self.order = [self.keys mutableCopy];
    CFPreferencesSetAppValue((__bridge CFStringRef)self.prefKey, NULL, WAM_DOMAIN);
    [self notify];
    [self.tableView reloadData];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.order.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return @"Drag the tabs into the order you want, left to right. Hidden tabs keep their place for when you show them again. Close WhatsApp from the App Switcher and reopen it to apply.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.textLabel.text = self.names[self.order[ip.row]] ?: self.order[ip.row];
    c.showsReorderControl = YES;
    return c;
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)ip { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip { return NO; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)ip { return YES; }
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSString *k = self.order[from.row];
    [self.order removeObjectAtIndex:from.row];
    [self.order insertObject:k atIndex:to.row];
    [self save];
}
@end
static void WAM_showWATabOrder(UIViewController *self, SEL _cmd) {
    WAMTabOrderController *c = [WAMTabOrderController new];
    c.prefKey = @"waTabOrder";
    c.keys = @[@"chats", @"updates", @"communities", @"calls", @"you"];
    c.names = @{@"chats": @"Chats", @"updates": @"Updates", @"communities": @"Communities", @"calls": @"Calls", @"you": @"You"};
    [self.navigationController pushViewController:c animated:YES];
}

__attribute__((constructor)) static void WAMRegisterController(void) {
    Class base = objc_getClass("PSListController");
    if (!base || objc_getClass("WAMRootListController")) return;
    Class c = objc_allocateClassPair(base, "WAMRootListController", 0);
    class_addMethod(c, NSSelectorFromString(@"specifiers"), (IMP)WAM_specifiers, "@@:");
    class_addMethod(c, NSSelectorFromString(@"bundle"), (IMP)WAM_bundle, "@@:");
    class_addMethod(c, NSSelectorFromString(@"showWATabOrder"), (IMP)WAM_showWATabOrder, "v@:");
    objc_registerClassPair(c);
}
