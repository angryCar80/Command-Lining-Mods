commands = {}

commands.hello = {
  name = "hello",
  description = "Says hello to the user",
  execute = function()
    print("Hello from Lua mod!")
  end
}

commands.bye = {
  name = "bye",
  description = "Says Bye to the user",
  execute = function()
    print("Bye from Lua mod!")
  end
}

commands.time = {
  name = "time",
  description = "Shows the current time",
  execute = function()
    print(os.date("Current time: %H:%M:%S"))
  end
}

commands.calc = {
  name = "calc",
  description = "Simple calculator example",
  execute = function()
    local a, b = 10, 5
    print(string.format("%d + %d = %d", a, b, a + b))
    print(string.format("%d * %d = %d", a, b, a * b))
  end
}
