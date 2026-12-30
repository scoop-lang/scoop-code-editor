#import <AppKit/AppKit.h>
#include <sys/resource.h>

static id editorField(id parent, NSString *value) {
    if ([parent respondsToSelector:@selector(accessibilityRole)] &&
        [[parent accessibilityRole] isEqual:NSAccessibilityTextAreaRole] &&
        (!value || [[parent accessibilityValue] isEqual:value]))
        return parent;
    if ([parent respondsToSelector:@selector(accessibilityChildren)]) {
        for (id child in [parent accessibilityChildren]) {
            id found = editorField(child, value);
            if (found) return found;
        }
    }
    return nil;
}

static int measureEditor(void *rawView, int step) {
    if (step == 0) {
        struct rusage usage;
        return getrusage(RUSAGE_SELF, &usage) == 0 ? (int)(usage.ru_maxrss / 1024) : -1;
    }
    NSView<NSTextInputClient> *view = (__bridge NSView<NSTextInputClient> *)rawView;
    if (step == 1) {
        [view setMarkedText:@"zhong" selectedRange:NSMakeRange(5, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
        return 0;
    }
    if (step == 2 || step == 4) {
        [view insertText:(step == 2 ? @"中" : @"q") replacementRange:NSMakeRange(NSNotFound, 0)];
        return 0;
    }
    if (step == 5) {
        NSRange actual;
        NSRect caret = [view firstRectForCharacterRange:view.selectedRange actualRange:&actual];
        return view.hasMarkedText && !NSIsEmptyRect(caret);
    }
    if (step == 3) {
        id field = editorField(view, nil);
        NSString *value = [field accessibilityValue];
        return value ? (int)[value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] : -1;
    }
    return -1;
}

// Run on the window owner thread using AppKit client methods.
static int probeEditor(void *rawView, int step) {
    NSView<NSTextInputClient> *view = (__bridge NSView<NSTextInputClient> *)rawView;
    NSRange actual = NSMakeRange(NSNotFound, 0);
    if (step == 0) {
        NSAttributedString *line = [view attributedSubstringForProposedRange:NSMakeRange(0, 4) actualRange:&actual];
        if (![line.string isEqualToString:@"A🙂B"] || !NSEqualRanges(actual, NSMakeRange(0, 4))) return 1;
        if (!NSEqualRanges(view.selectedRange, NSMakeRange(3, 0))) return 2;
        if ([view attributedSubstringForProposedRange:NSMakeRange(5, 1) actualRange:&actual]) return 3;
        id field = editorField(view, @"一\r\nA🙂B\r\n末");
        if (!field || !NSEqualRanges([field accessibilitySelectedTextRange], NSMakeRange(6, 0))) return 4;
        if (![[field accessibilityRole] isEqualToString:NSAccessibilityTextAreaRole]) return 11;
        NSRect caret = [view firstRectForCharacterRange:view.selectedRange actualRange:&actual];
        if (NSIsEmptyRect(caret)) return 5;
        [view setMarkedText:@"候\n选" selectedRange:NSMakeRange(3, 0) replacementRange:NSMakeRange(1, 2)];
        return 0;
    }
    if (step == 1) {
        if (!view.hasMarkedText) return 6;
        [view insertText:@"字" replacementRange:NSMakeRange(NSNotFound, 0)];
        return 0;
    }
    if (step == 2) {
        NSAttributedString *line = [view attributedSubstringForProposedRange:NSMakeRange(0, 3) actualRange:&actual];
        if (![line.string isEqualToString:@"A字B"] || view.hasMarkedText) return 7;
        id field = editorField(view, @"一\r\nA字B\r\n末");
        if (!field) return 8;
        if (![field isAccessibilitySelectorAllowed:@selector(setAccessibilitySelectedTextRange:)]) return 10;
        // Accessibility enters from the AppKit run loop, outside the application's callback.
        dispatch_async(dispatch_get_main_queue(), ^{
            [field setAccessibilitySelectedTextRange:NSMakeRange(0, 3)];
        });
        return 0;
    }
    if (step == 3) {
        NSAttributedString *selected = [view attributedSubstringForProposedRange:NSMakeRange(0, 6) actualRange:&actual];
        return [selected.string isEqualToString:@"一\r\nA字B"] ? 0 : 9;
    }
    if (step == 4 || step == 5 || step == 7) {
        NSAttributedString *line = [view attributedSubstringForProposedRange:NSMakeRange(0, 2) actualRange:&actual];
        if (![line.string isEqualToString:@"aa"]) return 12;
        if (!NSEqualRanges(view.selectedRange, NSMakeRange(1, 0))) return 15;
        if (view.hasMarkedText) return 16;
        if (step == 5) [view setMarkedText:@"草" selectedRange:NSMakeRange(1, 0) replacementRange:NSMakeRange(NSNotFound, 0)];
        if (step == 7) [view insertText:@"X" replacementRange:NSMakeRange(NSNotFound, 0)];
        return 0;
    }
    NSAttributedString *line = [view attributedSubstringForProposedRange:NSMakeRange(0, 3) actualRange:&actual];
    if (step == 6) return view.hasMarkedText && [line.string isEqualToString:@"a草a"] ? 0 : 13;
    return step == 8 && !view.hasMarkedText && [line.string isEqualToString:@"aXa"] ? 0 : 14;
}

// A tracking area can deliver physical movement even when the test window
// ignores mouse events. Filter only AppKit dispatch for this window. The probe
// sends its own events directly through the view and window below.
static id hoverMonitor;

__attribute__((destructor))
static void removeHoverMonitor(void) {
    if (hoverMonitor) [NSEvent removeMonitor:hoverMonitor];
    hoverMonitor = nil;
}

static void sendEditorMouse(void *rawView, int phase, double x, double y,
                              int count, int rectangle) {
    NSView *view = (__bridge NSView *)rawView;
    NSEventType type = phase == 0 ? NSEventTypeLeftMouseDown :
                       phase == 1 ? NSEventTypeLeftMouseDragged :
                       (phase == 3 || phase == 4) ? NSEventTypeMouseMoved : NSEventTypeLeftMouseUp;
    NSPoint point = [view convertPoint:NSMakePoint(x, y) toView:nil];
    NSEventModifierFlags flags = rectangle ? NSEventModifierFlagOption | NSEventModifierFlagShift : 0;
    NSEvent *event = [NSEvent mouseEventWithType:type location:point modifierFlags:flags
                                      timestamp:NSProcessInfo.processInfo.systemUptime
                                   windowNumber:view.window.windowNumber context:nil
                                    eventNumber:1 clickCount:count pressure:phase == 2 ? 0.0 : 1.0];
    if (phase == 0) [view mouseDown:event];
    else if (phase == 1) [view mouseDragged:event];
    else if (phase == 3) {
        if (!hoverMonitor) {
            __weak NSWindow *target = view.window;
            NSEventMask motion = NSEventMaskMouseMoved | NSEventMaskMouseEntered | NSEventMaskMouseExited;
            hoverMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:motion handler:^NSEvent *(NSEvent *e) {
                return e.window == target ? nil : e;
            }];
        }
        view.window.acceptsMouseMovedEvents = NO;
        [view mouseMoved:event];
    } else if (phase == 4) {
        [view.window sendEvent:event];
        // Exercise the application event path as well. This movement is
        // inside the view, over the blank space below the marked lines.
        NSPoint blank = [view convertPoint:NSMakePoint(60, NSMaxY(view.bounds) - 20) toView:nil];
        NSEvent *physical = [NSEvent mouseEventWithType:NSEventTypeMouseMoved location:blank
                                         modifierFlags:0 timestamp:event.timestamp
                                          windowNumber:event.windowNumber context:nil
                                           eventNumber:2 clickCount:0 pressure:0];
        [NSApp postEvent:physical atStart:NO];
    }
    else [view mouseUp:event];
}

static int driveNavigation(void *rawView, int phase) {
    NSView<NSTextInputClient> *view = (__bridge NSView<NSTextInputClient> *)rawView;
    NSRange actual = NSMakeRange(NSNotFound, 0);
    if (phase == 0) {
        NSUInteger digits = 0;
        while (true) {
            NSAttributedString *one = [view attributedSubstringForProposedRange:NSMakeRange(digits, 1)
                                                                    actualRange:&actual];
            if (!one.length) break;
            if (![NSCharacterSet.decimalDigitCharacterSet characterIsMember:[one.string characterAtIndex:0]])
                return 0;
            digits++;
        }
        if (!digits) return 0;
        [view insertText:@"17:2" replacementRange:NSMakeRange(0, digits)];
        return 1;
    }
    if (phase == 1) {
        NSAttributedString *text = [view attributedSubstringForProposedRange:NSMakeRange(0, 4)
                                                                 actualRange:&actual];
        return [text.string isEqualToString:@"17:2"];
    }
    NSString *key = phase == 2 ? @"\r" : @"\033";
    unsigned short code = phase == 2 ? 36 : 53;
    for (NSNumber *type in @[@(NSEventTypeKeyDown), @(NSEventTypeKeyUp)]) {
        NSEvent *event = [NSEvent keyEventWithType:type.unsignedIntegerValue location:NSZeroPoint
                                     modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                      windowNumber:view.window.windowNumber context:nil characters:key
                       charactersIgnoringModifiers:key isARepeat:NO keyCode:code];
        [view.window sendEvent:event];
    }
    return 1;
}

static id reviewButton(id node, NSString *name) {
    if ([node respondsToSelector:@selector(accessibilityRole)] &&
        [[node accessibilityRole] isEqual:NSAccessibilityButtonRole] &&
        ([[node accessibilityLabel] isEqual:name] || [[node accessibilityTitle] isEqual:name]))
        return node;
    if ([node respondsToSelector:@selector(accessibilityChildren)]) {
        for (id child in [node accessibilityChildren]) {
            id found = reviewButton(child, name);
            if (found) return found;
        }
    }
    return nil;
}

static int driveReview(void *rawView, int step) {
    NSView<NSTextInputClient> *view = (__bridge NSView<NSTextInputClient> *)rawView;
    if (step == 0) {
        id before = editorField(view, @"old\r\ncommon\nend");
        id after = editorField(view, @"new\ncommon\nlast");
        if (!before || !after) return 0;
        NSRect bounds = [before accessibilityFrame];
        NSPoint head = NSMakePoint(NSMinX(bounds) + 60, NSMaxY(bounds) - 6);
        NSPoint p = [view convertPoint:[view.window convertPointFromScreen:head] fromView:nil];
        sendEditorMouse(rawView, 0, p.x, p.y, 3, 0);
        sendEditorMouse(rawView, 2, p.x, p.y, 3, 0);
        return 1;
    }
    if (step == 1 || step == 2) {
        NSString *key = [NSString stringWithFormat:@"%C", (unichar)(step == 1 ? NSF6FunctionKey : NSF7FunctionKey)];
        for (NSNumber *type in @[@(NSEventTypeKeyDown), @(NSEventTypeKeyUp)]) {
            NSEvent *event = [NSEvent keyEventWithType:type.unsignedIntegerValue location:NSZeroPoint
                                         modifierFlags:NSEventModifierFlagFunction
                                             timestamp:NSProcessInfo.processInfo.systemUptime
                                          windowNumber:view.window.windowNumber context:nil characters:key
                           charactersIgnoringModifiers:key isARepeat:NO keyCode:step == 1 ? 97 : 98];
            [view.window sendEvent:event];
        }
        return 1;
    }
    if (step == 3) {
        [view setMarkedText:@"zhong" selectedRange:NSMakeRange(5, 0)
           replacementRange:NSMakeRange(NSNotFound, 0)];
        return 1;
    }
    if (step == 4) {
        [view insertText:@"中" replacementRange:NSMakeRange(NSNotFound, 0)];
        return 1;
    }
    NSArray *names = @[@"Ours + theirs", @"Apply preview", @"Finish", @"Base", @"Compare"];
    id button = reviewButton(view, names[step - 5]);
    if (!button || ![button isAccessibilityEnabled]) return 0;
    NSRect screen = [button accessibilityFrame];
    NSPoint center = NSMakePoint(NSMidX(screen), NSMidY(screen));
    NSPoint p = [view convertPoint:[view.window convertPointFromScreen:center] fromView:nil];
    sendEditorMouse(rawView, 0, p.x, p.y, 1, 0);
    sendEditorMouse(rawView, 2, p.x, p.y, 1, 0);
    return 1;
}

// Export the callback signatures as data so dlsym has one Scoop declaration.
typedef struct { int (*step)(void *, int); } ProbeExport;
typedef struct { void (*step)(void *, int, double, double, int, int); } MouseExport;
const ProbeExport scoop_editor_appkit_review = {driveReview};
const ProbeExport scoop_editor_appkit_navigation = {driveNavigation};
const ProbeExport scoop_editor_appkit_measure = {measureEditor};
const ProbeExport scoop_editor_appkit_probe = {probeEditor};
const MouseExport scoop_editor_appkit_mouse = {sendEditorMouse};
