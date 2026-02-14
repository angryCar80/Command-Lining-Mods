const std = @import("std");
const builtin = @import("builtin");
const root = @import("root");
const lua_mod = @import("lua_mod.zig");

const ModManager = lua_mod.ModManager;

var stdin_buffer: [512]u8 = undefined;
var stdout_buffer: [512]u8 = undefined;

var stdin_reader = std.fs.File.stdin().reader(&stdin_buffer);
const stdin = &stdin_reader.interface;
var stdout_writer = std.fs.File.stdout().writer(&stdout_buffer);
const stdout = &stdout_writer.interface;

fn clear() !void {
    try stdout.print("\x1B[2J\x1B[H", .{});
    try stdout.flush();
}

fn helpCommand() !void {
    try stdout.print("=== Available Commands ===\n", .{});
    try stdout.print("  exit  - Quit the application\n", .{});
    try stdout.print("  clear - Clear the screen\n", .{});
    try stdout.print("  help  - Show this help message\n", .{});
    try stdout.print("  mods  - List all loaded mods\n", .{});
    try stdout.print("\nType a command to execute it.\n", .{});
    try stdout.flush();
}

fn listModsCommand(mod_manager: ModManager) !void {
    try stdout.print("=== Loaded Mods ===\n", .{});
    mod_manager.listAllCommands();
    try stdout.flush();
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var mod_manager = ModManager.init(allocator);
    defer mod_manager.deinit();

    // Try to load mods from the mods directory
    const mods_dir = "mods";
    std.fs.cwd().makeDir(mods_dir) catch |err| switch (err) {
        error.PathAlreadyExists => {},
        else => return err,
    };
    mod_manager.loadModsFromDir(mods_dir) catch |err| {
        try stdout.print("Warning: Could not load mods: {any}\n", .{err});
        try stdout.flush();
    };

    try stdout.print("=== Welcome to ECSZig CLI ===\n", .{});
    try stdout.print("Type 'help' for available commands\n\n", .{});
    try stdout.flush();

    var running: bool = true;

    while (running) {
        try stdout.print("> ", .{});
        try stdout.flush();
        const line = stdin.takeDelimiterExclusive('\n') catch |err| {
            if (err == error.EndOfStream) {
                return;
            }
            return err;
        };

        const trimmed_line = if (builtin.os.tag == .windows)
            std.mem.trimRight(u8, line, "\r")
        else
            line;

        if (std.mem.eql(u8, line, "exit")) {
            running = false;
        } else if (std.mem.eql(u8, line, "clear")) {
            try clear();
        } else if (std.mem.eql(u8, line, "help")) {
            try helpCommand();
        } else if (std.mem.eql(u8, line, "mods")) {
            try listModsCommand(mod_manager);
        } else {
            // Try to execute a mod command
            if (mod_manager.findCommand(trimmed_line)) |found| {
                found[0].executeCommand(trimmed_line) catch |err| {
                    try stdout.print("Error executing command: {any}\n", .{err});
                    try stdout.flush();
                };
            } else {
                try stdout.print("Unknown command: '{s}'. Type 'help' for available commands.\n", .{trimmed_line});
                try stdout.flush();
            }
        }

        stdin.toss(1);
    }
}
