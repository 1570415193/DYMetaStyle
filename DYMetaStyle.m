// DYMetaStyle.m
// 独立辅助小插件：自动修改抖音播放页发布时间与属地标签的文字颜色，并移除「IP属地：」前缀。
// 特点：纯 Objective-C Runtime 编写，零外部框架依赖，不修改 HJJHelper 本体，无视混淆且兼容后续版本。

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// =========================================================================
// 自定义配置区（以后想换颜色或改前缀，直接在 GitHub 网页改这几行重新编译即可）
// =========================================================================

// 字体颜色：R / G / B / Alpha 范围均为 0.0 ~ 1.0
// 当前默认：亮翠绿 (#00EF40，透明度 0.91)
static const CGFloat kMetaColorR = 0.0;
static const CGFloat kMetaColorG = 0.9375;
static const CGFloat kMetaColorB = 0.25;
static const CGFloat kMetaColorA = 0.91;

// 把「IP属地：」替换为下面的文字（留空 @"" 表示直接删除，也可改成 @"📍" 等）
static NSString * const kIPPrefixReplacement = @"";

// =========================================================================
// 核心实现（通常无需修改）
// =========================================================================

static char kDYMetaLabelTagKey;

static IMP gOrigSetText = NULL;
static IMP gOrigSetTextColor = NULL;
static IMP gOrigSetAttributedText = NULL;
static IMP gOrigTimestampLabel = NULL;

static UIColor *DYTargetGreenColor(void) {
    static UIColor *color = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        color = [UIColor colorWithRed:kMetaColorR
                                green:kMetaColorG
                                 blue:kMetaColorB
                                alpha:kMetaColorA];
    });
    return color;
}

static BOOL DYIsTaggedLabel(UILabel *label) {
    if (!label) return NO;
    return objc_getAssociatedObject(label, &kDYMetaLabelTagKey) != nil;
}

static void DYTagLabel(UILabel *label) {
    if (!label) return;
    objc_setAssociatedObject(label, &kDYMetaLabelTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 兜底识别：如果未来版本改了 Element 类名，仍可通过单行「YYYY-MM-DD HH:mm:ss  IP属地：」特征自动识别并打标
static BOOL DYLooksLikeVideoMetaText(NSString *text) {
    if (!text) return NO;
    NSUInteger len = text.length;
    if (len < 24 || len > 90) return NO;
    if ([text rangeOfString:@"\n"].location != NSNotFound) return NO;
    if ([text rangeOfString:@"  IP属地："].location != NSNotFound ||
        [text rangeOfString:@"  IP属地:"].location != NSNotFound) {
        if ([text rangeOfString:@"-"].location != NSNotFound &&
            [text rangeOfString:@":"].location != NSNotFound) {
            if ([text rangeOfString:@"固定底部位置"].location != NSNotFound) return NO;
            return YES;
        }
    }
    return NO;
}

static NSString *DYCleanMetaText(NSString *text) {
    if (!text) return nil;
    NSString *result = text;
    if ([result rangeOfString:@"IP属地："].location != NSNotFound) {
        result = [result stringByReplacingOccurrencesOfString:@"IP属地：" withString:kIPPrefixReplacement];
    }
    if ([result rangeOfString:@"IP属地:"].location != NSNotFound) {
        result = [result stringByReplacingOccurrencesOfString:@"IP属地:" withString:kIPPrefixReplacement];
    }
    return result;
}

static void DYCallOrigSetText(UILabel *label, NSString *text) {
    if (gOrigSetText) {
        ((void (*)(id, SEL, NSString *))gOrigSetText)(label, @selector(setText:), text);
    }
}

static void DYCallOrigSetTextColor(UILabel *label, UIColor *color) {
    if (gOrigSetTextColor) {
        ((void (*)(id, SEL, UIColor *))gOrigSetTextColor)(label, @selector(setTextColor:), color);
    }
}

static void DYCallOrigSetAttributedText(UILabel *label, NSAttributedString *attrText) {
    if (gOrigSetAttributedText) {
        ((void (*)(id, SEL, NSAttributedString *))gOrigSetAttributedText)(label, @selector(setAttributedText:), attrText);
    }
}

static void DYApplyStyleToLabel(UILabel *label) {
    if (![label isKindOfClass:[UILabel class]]) return;
    DYTagLabel(label);
    DYCallOrigSetTextColor(label, DYTargetGreenColor());

    NSString *curText = label.text;
    if (curText.length > 0) {
        NSString *cleaned = DYCleanMetaText(curText);
        if (cleaned && ![cleaned isEqualToString:curText]) {
            DYCallOrigSetText(label, cleaned);
        }
    }
}

static void DYHookedSetText(UILabel *self, SEL _cmd, NSString *text) {
    BOOL tagged = DYIsTaggedLabel(self);
    if (!tagged && DYLooksLikeVideoMetaText(text)) {
        DYTagLabel(self);
        tagged = YES;
    }
    if (tagged) {
        NSString *cleaned = DYCleanMetaText(text);
        DYCallOrigSetText(self, cleaned);
        DYCallOrigSetTextColor(self, DYTargetGreenColor());
        return;
    }
    DYCallOrigSetText(self, text);
}

static void DYHookedSetTextColor(UILabel *self, SEL _cmd, UIColor *color) {
    if (DYIsTaggedLabel(self)) {
        DYCallOrigSetTextColor(self, DYTargetGreenColor());
        return;
    }
    DYCallOrigSetTextColor(self, color);
}

static void DYHookedSetAttributedText(UILabel *self, SEL _cmd, NSAttributedString *attrText) {
    BOOL tagged = DYIsTaggedLabel(self);
    if (!tagged && attrText && DYLooksLikeVideoMetaText(attrText.string)) {
        DYTagLabel(self);
        tagged = YES;
    }
    if (tagged && attrText.length > 0) {
        NSMutableAttributedString *mAttr = [attrText mutableCopy];
        NSArray<NSString *> *targets = @[@"IP属地：", @"IP属地:"];
        for (NSString *kw in targets) {
            NSRange range = [mAttr.string rangeOfString:kw];
            while (range.location != NSNotFound) {
                [mAttr replaceCharactersInRange:range withString:kIPPrefixReplacement];
                range = [mAttr.string rangeOfString:kw];
            }
        }
        if (mAttr.length > 0) {
            [mAttr addAttribute:NSForegroundColorAttributeName
                          value:DYTargetGreenColor()
                          range:NSMakeRange(0, mAttr.length)];
        }
        DYCallOrigSetAttributedText(self, mAttr);
        DYCallOrigSetTextColor(self, DYTargetGreenColor());
        return;
    }
    DYCallOrigSetAttributedText(self, attrText);
}

static id DYHookedTimestampLabel(id self, SEL _cmd) {
    id lbl = nil;
    if (gOrigTimestampLabel) {
        lbl = ((id (*)(id, SEL))gOrigTimestampLabel)(self, _cmd);
    }
    if ([lbl isKindOfClass:[UILabel class]]) {
        DYApplyStyleToLabel((UILabel *)lbl);
    }
    return lbl;
}

static void DYInstallUILabelHooks(void) {
    Class cls = [UILabel class];
    Method mText = class_getInstanceMethod(cls, @selector(setText:));
    if (mText) {
        gOrigSetText = method_setImplementation(mText, (IMP)DYHookedSetText);
    }
    Method mColor = class_getInstanceMethod(cls, @selector(setTextColor:));
    if (mColor) {
        gOrigSetTextColor = method_setImplementation(mColor, (IMP)DYHookedSetTextColor);
    }
    Method mAttr = class_getInstanceMethod(cls, @selector(setAttributedText:));
    if (mAttr) {
        gOrigSetAttributedText = method_setImplementation(mAttr, (IMP)DYHookedSetAttributedText);
    }
}

static void DYInstallTimestampElementHook(void) {
    Class cls = NSClassFromString(@"AWEPlayInteractionTimestampElement");
    if (!cls) return;
    SEL sel = NSSelectorFromString(@"timestampLabel");
    Method m = class_getInstanceMethod(cls, sel);
    if (m && method_getImplementation(m) != (IMP)DYHookedTimestampLabel) {
        gOrigTimestampLabel = method_setImplementation(m, (IMP)DYHookedTimestampLabel);
    }
}

__attribute__((constructor))
static void DYMetaStyleEntry(void) {
    @autoreleasepool {
        // 立即挂载 UILabel 钩子（零耗时、不阻塞启动）
        DYInstallUILabelHooks();

        // 稍后挂载 AWEPlayInteractionTimestampElement 钩子，确保套在 HJJHelper 外层
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            DYInstallTimestampElementHook();
        });
    }
}
