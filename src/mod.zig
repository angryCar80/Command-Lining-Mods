const std = @import("std");

pub const Command = struct {
    name: []const u8,
    description: []const u8,
    handler: *const fn () anyerror!void,

    pub fn init(name: []const u8, description: []const u8, handler: *const fn () anyerror!void) Command {
        return .{
            .name = name,
            .description = description,
            .handler = handler,
        };
    }

    pub fn execute(self: Command) !void {
        try self.handler();
    }

    pub fn matches(self: Command, input: []const u8) bool {
        return std.mem.eql(u8, self.name, input);
    }
};

pub const Mod = struct {
    name: []const u8,
    file_path: []const u8,
    commands: std.ArrayList(Command),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, name: []const u8, file_path: []const u8) Mod {
        return .{
            .name = name,
            .file_path = file_path,
            .commands = .empty,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Mod) void {
        // Free the duplicated strings in each command
        for (self.commands.items) |cmd| {
            self.allocator.free(cmd.name);
            self.allocator.free(cmd.description);
        }
        self.commands.deinit(self.allocator);
    }

    pub fn addCommand(self: *Mod, cmd: Command) !void {
        try self.commands.append(self.allocator, cmd);
    }

    pub fn findCommand(self: Mod, input: []const u8) ?Command {
        for (self.commands.items) |cmd| {
            if (cmd.matches(input)) {
                return cmd;
            }
        }
        return null;
    }

    pub fn listCommands(self: Mod) void {
        std.debug.print("Commands in module '{s}':\n", .{self.name});
        for (self.commands.items) |cmd| {
            std.debug.print("  {s} - {s}\n", .{ cmd.name, cmd.description });
        }
    }
};
