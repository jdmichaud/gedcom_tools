const std = @import("std");
const clap = @import("clap");
const misc = @import("misc");
const vaxis = @import("vaxis");
const gedcom = @import("gedcom");

const stdout = std.io.getStdOut().writer();
const stderr = std.io.getStdErr().writer();

/// Set the default panic handler to the vaxis panic_handler. This will clean up the terminal if any
/// panics occur
pub const panic = vaxis.panic_handler;

pub const std_options: std.Options = .{
    .logFn = myLogFn,
};

var output_writer: std.fs.File.Writer = undefined;
pub fn myLogFn(
    comptime message_level: std.log.Level,
    comptime scope: @TypeOf(.EnumLiteral),
    comptime format: []const u8,
    args: anytype,
) void {
    const level_txt = comptime message_level.asText();
    const prefix2 = if (scope == .default) ": " else "(" ++ @tagName(scope) ++ "): ";
    nosuspend {
        output_writer.print(level_txt ++ prefix2 ++ format ++ "\n", args) catch return;
    }
}

/// Our main application state
const Model = struct {
    family_tree: gedcom.FamilyTree,
    list_view: vaxis.vxfw.ListView,
    text_widgets: []vaxis.vxfw.Text,

    /// Helper function to return a vxfw.Widget struct
    pub fn widget(self: *Model) vaxis.vxfw.Widget {
        return .{
            .userdata = self,
            .eventHandler = Model.typeErasedEventHandler,
            .drawFn = Model.typeErasedDrawFn,
        };
    }

    fn listBuilder(ptr: *const anyopaque, idx: usize, cursor: usize) ?vaxis.vxfw.Widget {
        const self: *const Model = @ptrCast(@alignCast(ptr));
        if (idx >= self.family_tree.individuals.items.len) return null;

        self.text_widgets[idx].text = self.family_tree.individuals.items[idx].name orelse "anonymous";
        if (idx == cursor) {
            self.text_widgets[idx].style = .{ .reverse = true };
        } else {
            self.text_widgets[idx].style = .{ .reverse = false };
        }
        return self.text_widgets[idx].widget();
    }

    /// This function will be called from the vxfw runtime.
    fn typeErasedEventHandler(ptr: *anyopaque, ctx: *vaxis.vxfw.EventContext, event: vaxis.vxfw.Event) anyerror!void {
        const self: *Model = @ptrCast(@alignCast(ptr));
        switch (event) {
            // The root widget is always sent an init event as the first event. Users of the
            // library can also send this event to other widgets they create if they need to do
            // some initialization.
            .init => return ctx.requestFocus(self.list_view.widget()),
            .key_press => |key| {
                if (key.matches('c', .{ .ctrl = true })) {
                    ctx.quit = true;
                    return;
                }
                return self.list_view.handleEvent(ctx, event);
            },
            // We can request a specific widget gets focus. In this case, we always want to focus
            // our button. Having focus means that key events will be sent up the widget tree to
            // the focused widget, and then bubble back down the tree to the root. Users can tell
            // the runtime the event was handled and the capture or bubble phase will stop
            // .focus_in => return ctx.requestFocus(self.button.widget()),
            else => {},
        }
    }

    /// This function is called from the vxfw runtime. It will be called on a regular interval, and
    /// only when any event handler has marked the redraw flag in EventContext as true. By
    /// explicitly requiring setting the redraw flag, vxfw can prevent excessive redraws for events
    /// which don't change state (ie mouse motion, unhandled key events, etc)
    fn typeErasedDrawFn(ptr: *anyopaque, ctx: vaxis.vxfw.DrawContext) std.mem.Allocator.Error!vaxis.vxfw.Surface {
        const self: *Model = @ptrCast(@alignCast(ptr));
        // The DrawContext is inspired from Flutter. Each widget will receive a minimum and maximum
        // constraint. The minimum constraint will always be set, even if it is set to 0x0. The
        // maximum constraint can have null width and/or height - meaning there is no constraint in
        // that direction and the widget should take up as much space as it needs. By calling size()
        // on the max, we assert that it has some constrained size. This is *always* the case for
        // the root widget - the maximum size will always be the size of the terminal screen.
        const max_size = ctx.max.size();

        const flex_row = vaxis.vxfw.FlexRow{
            .children = &.{
                vaxis.vxfw.FlexItem.init((vaxis.vxfw.Text{ .text = "Individuals", .style = .{ .reverse = true } }).widget(), 0),
                vaxis.vxfw.FlexItem.init((vaxis.vxfw.Text{ .text = "Families", .style = .{ .reverse = false } }).widget(), 0),
            },
        };
        const top_row: vaxis.vxfw.SubSurface = .{
            .origin = .{ .row = 0, .col = 0 },
            .surface = try flex_row.draw(ctx),
        };

        const list_view: vaxis.vxfw.SubSurface = .{
            .origin = .{ .row = 1, .col = 0 },
            .surface = try self.list_view.draw(ctx.withConstraints(
                ctx.min,
                .{ .width = max_size.width, .height = max_size.height - 3 },
            )),
        };

        // We also can use our arena to allocate the slice for our SubSurfaces. This slice only
        // needs to live until the next frame, making this safe.
        const children = try ctx.arena.alloc(vaxis.vxfw.SubSurface, 2);
        children[0] = top_row;
        children[1] = list_view;

        return .{
            // A Surface must have a size. Our root widget is the size of the screen
            .size = max_size,
            .widget = self.widget(),
            // We didn't actually need to draw anything for the root. In this case, we can set
            // buffer to a zero length slice. If this slice is *not zero length*, the runtime will
            // assert that its length is equal to the size.width * size.height.
            .buffer = &.{},
            .children = children,
        };
    }
};

/// Keep our main function small. Typically handling arg parsing and initialization only
pub fn main() !u8 {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    const parsedArgs = clap.parser(clap.ArgDescriptor{
        .name = "gedit",
        .description = "Converts from gedcom to json",
        .withHelp = true,
        .version = "0.1.0",
        .expectArgs = &[_][]const u8{ "gedcomfile" },
        .options = &[_]clap.OptionDescription{ .{
          .short = "l",
          .long = "log-level",
          .help = "log level: info or debug (default info)",
          .arg = .{ .name = "loglevel", .type = []const u8 },
        }, .{
          .short = "f",
          .long = "log-file <path_to_file>",
          .help = "log to a file",
          .arg = .{ .name = "logfile", .type = []const u8 },
        } },
    }).parse(args);


    const log_file = if (parsedArgs.getOption([]const u8, "log-file")) |log_file| blk: {
        break :blk log_file;
    } else "gedit.log";
    var output_file = try std.fs.cwd().createFile(
      log_file,
      .{},
    );
    defer output_file.close();
    // append to the file
    try output_file.seekFromEnd(0); // does not work
    output_writer = output_file.writer();

    const filepath = parsedArgs.arguments.items[0];
    const buffer = misc.load(filepath) catch |err| {
        try stderr.print("error: {}, trying to open {s}\n", .{ err, filepath });
        return 1;
    };
    defer std.posix.munmap(buffer);

    // Load and parse the file to generate the family tree
    var diagnostic: gedcom.ParseDiagnostic = undefined;
    const gedcom_entries = try gedcom.parseGedcom(allocator, buffer, &diagnostic);
    defer allocator.free(gedcom_entries);
    std.log.debug("loaded {} entries", .{ gedcom_entries.len });
    var family_tree = try gedcom.compileFamilyTree(allocator, gedcom_entries);
    defer family_tree.deinit();

    // We will provide model as anyopaque pointer here and there so we need a
    // stable pointer on the heap, not a static pointer that could be moved around
    const model = try allocator.create(Model);
    defer allocator.destroy(model);

    const text_widgets = try allocator.alloc(vaxis.vxfw.Text, 500);
    defer allocator.free(text_widgets);
    for (text_widgets) |*widget| {
        widget.* = .{ .text = "" };
    }

    model.* = .{
        .family_tree = family_tree,
        .list_view = .{
            .children = .{
                .builder = .{
                    .userdata = model,
                    .buildFn = Model.listBuilder,
                },
            },
        },
        .text_widgets = text_widgets,
    };

    var app = try vaxis.vxfw.App.init(allocator);
    defer app.deinit();
    try app.run(model.widget(), .{});
    return 0;
}
