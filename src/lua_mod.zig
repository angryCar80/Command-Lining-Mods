const std = @import("std");
const zlua = @import("zlua");
const mod = @import("mod.zig");

const Command = mod.Command;
const Mod = mod.Mod;

// Global Lua state reference for the print callback
var global_lua: ?*zlua.Lua = null;

// C function for Lua to call to print output
fn zigPrint(state: ?*zlua.LuaState) callconv(.c) c_int {
    _ = state;

    if (global_lua) |lua| {
        const n = lua.getTop();

        var stdout_buffer: [1024]u8 = undefined;
        var stdout_writer = std.fs.File.stdout().writer(&stdout_buffer);
        const stdout = &stdout_writer.interface;

        var i: i32 = 1;
        while (i <= n) : (i += 1) {
            if (lua.isString(i)) {
                const str = lua.toString(i) catch continue;
                stdout.print("{s}", .{str}) catch {};
                if (i < n) {
                    stdout.print("\t", .{}) catch {};
                }
            }
        }
        stdout.print("\n", .{}) catch {};
        stdout.flush() catch {};
    }

    return 0;
}

pub const LuaMod = struct {
    mod: Mod,
    lua: *zlua.Lua,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, name: []const u8, file_path: []const u8) !LuaMod {
        const lua = try zlua.Lua.init(allocator);
        global_lua = lua;

        const self = LuaMod{
            .mod = Mod.init(allocator, name, file_path),
            .lua = lua,
            .allocator = allocator,
        };

        // Open Lua standard libraries
        self.lua.openLibs();

        // Register Zig print function as global "print" (override the default)
        self.lua.pushFunction(zigPrint);
        self.lua.setGlobal("print");

        return self;
    }

    pub fn deinit(self: *LuaMod) void {
        self.mod.deinit();
        self.lua.deinit();
    }

    pub fn load(self: *LuaMod) !void {
        const file = try std.fs.cwd().openFile(self.mod.file_path, .{});
        defer file.close();

        const content = try file.readToEndAlloc(self.allocator, 1024 * 1024);
        defer self.allocator.free(content);

        const content_z = try self.allocator.dupeZ(u8, content);
        defer self.allocator.free(content_z);

        try self.lua.doString(content_z);

        // Load commands table from Lua
        const lua_type = self.lua.getGlobal("commands") catch {
            self.lua.pop(1);
            return;
        };
        if (lua_type == .table) {
            self.lua.pushNil();
            while (self.lua.next(-2)) {
                // key at -2, value at -1
                if (self.lua.isTable(-1)) {
                    _ = self.lua.getField(-1, "name");
                    const name = self.lua.toString(-1) catch continue;
                    self.lua.pop(1);

                    _ = self.lua.getField(-1, "description");
                    const description = self.lua.toString(-1) catch "No description";
                    self.lua.pop(1);

                    const cmd = Command.init(
                        try self.allocator.dupe(u8, name),
                        try self.allocator.dupe(u8, description),
                        dummyHandler,
                    );
                    try self.mod.addCommand(cmd);
                }
                self.lua.pop(1); // pop value, keep key for next iteration
            }
        }
        self.lua.pop(1); // pop commands table
    }

    fn dummyHandler() !void {
        // Lua commands will be executed directly in executeCommand
    }

    pub fn executeCommand(self: *LuaMod, cmd_name: []const u8) !void {
        // Get the commands table
        _ = self.lua.getGlobal("commands") catch {
            return error.LuaRuntime;
        };

        // Convert cmd_name to null-terminated string
        const cmd_name_z = try self.allocator.dupeZ(u8, cmd_name);
        defer self.allocator.free(cmd_name_z);

        // Get the command from the commands table
        _ = self.lua.getField(-1, cmd_name_z);

        if (!self.lua.isTable(-1)) {
            self.lua.pop(2); // pop nil and commands table
            return error.LuaRuntime;
        }

        // Get the execute function from the command table
        _ = self.lua.getField(-1, "execute");

        if (!self.lua.isFunction(-1)) {
            self.lua.pop(3); // pop non-function, command table, and commands table
            return error.LuaRuntime;
        }

        // The function is at -1, we need to remove the tables below it
        // Move function to position -3 (below the two tables)
        self.lua.insert(-3);
        // Now pop the two tables, leaving just the function
        self.lua.pop(2);

        // Call the function
        self.lua.protectedCall(.{ .args = 0, .results = 0 }) catch {
            return error.LuaRuntime;
        };
    }
};

pub const ModManager = struct {
    mods: std.ArrayList(LuaMod),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) ModManager {
        return .{
            .mods = .empty,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *ModManager) void {
        for (self.mods.items) |*mod_item| {
            mod_item.deinit();
        }
        self.mods.deinit(self.allocator);
    }

    pub fn loadMod(self: *ModManager, name: []const u8, file_path: []const u8) !void {
        var lua_mod = try LuaMod.init(self.allocator, name, file_path);
        try lua_mod.load();
        try self.mods.append(self.allocator, lua_mod);
        std.debug.print("Loaded mod: {s}\n", .{name});
    }

    pub fn loadModsFromDir(self: *ModManager, dir_path: []const u8) !void {
        var dir = try std.fs.cwd().openDir(dir_path, .{ .iterate = true });
        defer dir.close();

        var iter = dir.iterate();
        while (try iter.next()) |entry| {
            if (entry.kind == .file and std.mem.endsWith(u8, entry.name, ".lua")) {
                const path = try std.fs.path.join(self.allocator, &.{ dir_path, entry.name });
                defer self.allocator.free(path);

                const name = entry.name[0 .. entry.name.len - 4]; // remove .lua
                try self.loadMod(name, path);
            }
        }
    }

    pub fn findCommand(self: ModManager, input: []const u8) ?struct { *LuaMod, Command } {
        for (self.mods.items) |*lua_mod| {
            if (lua_mod.mod.findCommand(input)) |cmd| {
                return .{ lua_mod, cmd };
            }
        }
        return null;
    }

    pub fn listAllCommands(self: ModManager) void {
        for (self.mods.items) |*lua_mod| {
            lua_mod.mod.listCommands();
        }
    }
};
