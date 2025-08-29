const std = @import("std");
const misc = @import("misc");
const clap = @import("clap");
const gedcom = @import("gedcom.zig");

const stdout = std.io.getStdOut().writer();
const stderr = std.io.getStdErr().writer();

pub const std_options: std.Options = .{
    .logFn = logFn,
    .log_level = .debug,
};

var log_level = std.log.default_level;

fn logFn(
    comptime message_level: std.log.Level,
    comptime scope: @TypeOf(.enum_literal),
    comptime format: []const u8,
    args: anytype,
) void {
    if (@intFromEnum(message_level) <= @intFromEnum(log_level)) {
        std.log.defaultLog(message_level, scope, format, args);
    }
}

pub fn main() !void {
  var general_purpose_allocator = std.heap.GeneralPurposeAllocator(.{
    // you need this to true for `total_requested_bytes` to be available
    .enable_memory_limit = true,
  }){};
  defer _ = general_purpose_allocator.deinit();
  const allocator = general_purpose_allocator.allocator();

  const args = try std.process.argsAlloc(allocator);
  defer std.process.argsFree(allocator, args);

  const parsedArgs = clap.parser(clap.ArgDescriptor{
    .name = "gedcom2json",
    .description = "Converts from gedcom to json",
    .withHelp = true,
    .version = "0.1.0",
    .minNbArgs = 1,
    .expectArgs = &[_][]const u8{ "gedcomfiles" },
    .options = &[_]clap.OptionDescription{ .{
      .short = "l",
      .long = "log-level",
      .help = "log level: info or debug (default info)",
      .arg = .{ .name = "loglevel", .type = []const u8 },
    } },
  }).parse(args);

  log_level = if (parsedArgs.getOption([]const u8, "log-level")) |ll|
    std.meta.stringToEnum(std.log.Level, ll) orelse std.log.Level.info else std.log.Level.info;

  for (parsedArgs.arguments.items) |filepath| {
    const buffer = misc.load(filepath) catch |err| {
      try stderr.print("error: {}, trying to open {s}\n", .{ err, filepath });
      std.posix.exit(1);
    };
    defer std.posix.munmap(buffer);

    var timer = std.time.Timer.start() catch @panic("need timer to work");
    var diagnostic: gedcom.ParseDiagnostic = undefined;
    const gedcom_entries = try gedcom.parseGedcom(allocator, buffer, &diagnostic);
    defer allocator.free(gedcom_entries);
    std.log.debug("loaded {} entries", .{ gedcom_entries.len });
    var family_tree = try gedcom.compileFamilyTree(allocator, gedcom_entries);
    defer family_tree.deinit();
    std.log.debug("loaded and compiled in {d}ms", .{ @as(f32, @floatFromInt(timer.read())) / @as(f32, @floatFromInt(std.time.ns_per_s)) });
    // Dump to json
    try stdout.print("{}\n", .{ std.json.fmt(family_tree, .{ .emit_null_optional_fields = false }) });

    std.log.debug("total requested bytes {}", .{ general_purpose_allocator.total_requested_bytes });
  }
}
