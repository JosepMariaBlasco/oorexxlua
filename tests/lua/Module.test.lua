--[[ Module.test.lua: the Lua module, require "oorexx" (docs/design.md,
*Lua → ooRexx*): values both ways, eval, run, routine, errors, the host's
state as .lua, coroutines, nesting, interpreter instances, threads.
Run by tests/run.sh.  Licensed under the Apache License, Version 2.0. ]]

local T = dofile(os.getenv("ORXLUA_HARNESS"))
local HERE = os.getenv("ORXLUA_TESTS")             -- tests/lua
local rexx = require "oorexx"

T.test("eval: Rexx values in Lua, by the rule that loses nothing", function()
  T.eq(rexx.eval("6 * 7"), 42)
  T.eq(rexx.eval("-7"), -7)
  T.eq(rexx.eval("1/4"), 0.25)
  T.eq(rexx.eval("1/3"), 0.333333333)
  T.eq(rexx.eval("format(3.1, , 2)"), "3.10")       -- a float would lose the 0
  T.eq(rexx.eval("1E3"), "1E3")
  T.eq(rexx.eval("2**100"), 1.2676506e30)          -- Rexx's exponent form, as a float writes it
  T.eq(rexx.eval("'1E+3'"), "1E+3")                -- a float writes 1000.0
  T.eq(rexx.eval("'007'"), "007")
  T.eq(rexx.eval("12345678901234567890"), "12345678901234567890")   -- not in 64 bits
  T.eq(rexx.eval(".nil"), nil)
  T.eq(rexx.eval("'abc'~reverse"), "cba")
end)

T.test("eval: arguments are arg(1), arg(2) ...", function()
  T.eq(rexx.eval("arg(1) + arg(2)", 40, 2), 42)
  T.eq(rexx.eval("arg()", 1, nil, 3), 3)
  T.eq(rexx.eval("arg(2, 'O')", 1, nil, 3), 1)       -- nil: an omitted argument
  T.eq(rexx.eval("arg(1) arg(2)", true, false), "1 0")
  -- booleans are .LogicalWrapper in Rexx, and booleans again back in Lua
  T.eq(rexx.eval("arg(1)~class~id arg(2)~isA(.LogicalWrapper)", true, false), "LogicalWrapper 1")
  T.eq(rexx.eval("arg(1)", false), false)
  T.eq(rexx.eval(".LogicalWrapper~true"), true)
  T.eq(rexx.eval(".true"), 1)                          -- .true is the string "1"
  local r = rexx.interpreter{}                         -- one class for every instance (measured)
  T.eq(r.eval("arg(1)~isA(.LogicalWrapper)", true), 1)        -- (isA gives .true, the string "1")
  T.eq(r.eval(".LogicalWrapper~false"), false)
  r.close()
  T.eq(rexx.eval("arg(1)", 2^10), 1024.0)            -- a float makes the round trip
  T.eq(rexx.eval("arg(1)", 0.1 + 0.2), 0.1 + 0.2)
end)

T.test("Arrays come as tables; other objects by reference", function()
  local a = rexx.eval(".array~of(1, 'b', 2.5)")
  T.eq(type(a), "table"); T.eq(#a, 3); T.eq(a[1], 1); T.eq(a[2], "b"); T.eq(a[3], 2.5)
  local d = rexx.eval(".directory~new")
  T.eq(type(d), "userdata")
  d.name = "Ann"                                     -- NAME=
  T.eq(d:name(), "Ann")
  T.eq(d:items(), 1); T.eq(#d, 1)
  T.eq(rexx.eval("arg(1)~name", d), "Ann")
  T.eq(rexx.eval("arg(1)", d), d)                    -- the same object, the same userdata
  T.eq(tostring(d), "a Directory")
end)

T.test("Lua values in Rexx are .LuaObjects of this Lua", function()
  local t = {10, 20, 30, name = "t"}
  T.eq(rexx.eval("arg(1)~luaType", t), "table")
  T.eq(rexx.eval("arg(1)[2]", t), 20)
  T.eq(rexx.eval("arg(1)~name", t), "t")
  T.eq(rexx.eval("arg(1)", t), t)                    -- back as the same table
  rexx.routine("use arg t; t[4] = 40")(t)
  T.eq(t[4], 40)
  T.eq(rexx.eval("arg(1)~concat(arg(2), '-')", table, t), "10-20-30-40")
  T.eq(rexx.eval("arg(1)~call(6)", function(x) return x * 7 end), 42)
end)

T.test(".lua is the state of the Lua that runs ooRexx: its globals", function()
  answer = 42
  T.eq(rexx.eval(".lua~global('answer')"), 42)
end)

T.test(".lua is the state of the Lua that runs ooRexx: eval", function()
  rexx.eval(".lua~eval('fromRexx = ...', 'hi')")
  T.eq(fromRexx, "hi")
end)

T.test(".lua cannot be closed from Rexx", function()
  T.fails("closed by that Lua, not by Rexx", rexx.eval, ".lua~close")
  T.eq(rexx.eval(".lua~isClosed"), 0)
end)

T.test("routine: a Rexx routine as a Lua function", function()
  local times = rexx.routine("use arg a, b; return a * b")
  T.eq(type(times), "function")
  T.eq(times(6, 7), 42)
  T.eq(table.concat({3, 1, 2}, ","), "3,1,2")
  local t = {3, 1, 2}
  table.sort(t, rexx.routine("return arg(1) < arg(2)") and function(a, b)
    return rexx.routine("return arg(1) < arg(2)")(a, b) == 1 end)
  T.eq(table.concat(t, ","), "1,2,3")
  T.fails("Rexx error 40.", rexx.routine("return abs()", "MINE"))
  local r = rexx.routine("return .LuaState~new~eval('return 6 * 7')")   -- lua.cls's classes are there
  T.eq(r(), 42)
end)

T.test("run: CALL a program", function()
  local r = rexx.interpreter{rexx_path = HERE}
  T.eq(r.run("hello.rex", "world"), "hello world")
  T.eq(r.run(HERE .. "/hello.rex", "you"), "hello you")
  r.close()
  T.fails("Rexx error 3.901", rexx.run, "no-such-program.rex")
end)

T.test("Rexx conditions are Lua errors", function()
  T.fails("Rexx error 41.1", rexx.eval, "1 + 'a'")
  T.fails("Rexx error 35.1", rexx.eval, "1 +")
  T.fails("Rexx error 43.1", rexx.eval, "nosuchfunction(1)")
  local ok, err = pcall(rexx.routine("raise syntax 98.900 array ('mine')"))
  T.ok(not ok); T.ok(tostring(err):find("mine", 1, true), err)
  ok, err = pcall(rexx.routine("raise syntax 98.900 array ('a' || '00'x || 'b')"))
  T.ok(not ok); T.ok(tostring(err):find("a\0b", 1, true), "a NUL in the message stays")
  -- and Lua errors inside Rexx come back as Lua errors
  T.fails("boom", rexx.eval, ".lua~eval(\"error('boom')\")")
end)

T.test("Rexx errors are tables with the condition's fields", function()
  local ok, e = pcall(rexx.routine("x = 1\nreturn x + 'a'", "BAD"))
  T.ok(not ok)
  T.eq(type(e), "table")
  T.eq(e.condition, "SYNTAX")
  T.eq(e.code, "41.1")
  T.eq(e.rc, 41)
  T.eq(e.errortext, "Bad arithmetic conversion.")
  T.eq(e.message, 'Nonnumeric value ("a") used in arithmetic operation.')
  T.eq(e.program, "BAD")
  T.eq(e.line, 2)
  T.ok(e.traceback:find("*-* return x + 'a'", 1, true), e.traceback)
  T.eq(tostring(e), 'Rexx error 41.1: Nonnumeric value ("a") used in arithmetic operation.')
  T.eq("> " .. e, '> Rexx error 41.1: Nonnumeric value ("a") used in arithmetic operation.')
  T.eq(e .. "!", 'Rexx error 41.1: Nonnumeric value ("a") used in arithmetic operation.!')
  T.eq(getmetatable(e), "RexxError")
  -- a Rexx object the host calls outside any Rexx code
  local d = rexx.eval(".directory~new")
  ok, e = pcall(function() return d:put() end)
  T.eq(e.code, "88.901")
  -- in another instance
  local r = rexx.interpreter{}
  ok, e = pcall(r.eval, "1 + 'a'")
  T.eq(e.code, "41.1")
  r.close()
end)

T.test("errors come back as themselves", function()
  -- a Rexx error that Lua raises again is that Rexx error in Rexx
  local relay = rexx.routine("use arg f; do; f~call; catch c = syntax; return 'code' c~code; end; return 'none'")
  T.eq(relay(function() local ok, e = pcall(rexx.eval, "1 + 'a'"); error(e) end), "code 41.1")
  T.eq(relay(function() error("boom") end), "code 98.900")
  -- a Lua error value that goes through Rexx is that value in Lua
  local mine = {code = 42}
  local ok, e = pcall(rexx.routine("use arg f; f~call"), function() error(mine) end)
  T.ok(rawequal(e, mine), "the same table")
  ok, e = pcall(rexx.eval, ".lua~eval(\"error('boom', 0)\")")
  T.eq(e, "boom")
  -- through two levels of Rexx and Lua
  ok, e = pcall(rexx.routine("use arg f; return .lua~eval('local f = ...; return f()', f)"), function() error(mine) end)
  T.ok(rawequal(e, mine), "the same table, twice through")
end)

T.test("a THROW (ooRexx RFE #31) in Rexx code is a Lua error, and comes back thrown", function()
  -- from an internal routine, past the code that called it
  local ok, e = pcall(rexx.routine('call r; return "not reached"; r: throw user badConfig description "missing key"'))
  T.ok(not ok)
  T.eq(getmetatable(e), "RexxError")
  T.eq(e.condition, "USER BADCONFIG")
  T.eq(e.description, "missing key")
  T.eq(e.thrown, true)
  T.eq(tostring(e), "Rexx condition USER BADCONFIG: missing key", "the description, as error 4.901 shows it")
  T.eq(rexx.eval("6 * 7"), 42, "nothing pending")
  -- raised (RAISE), or an error of the interpreter: not thrown
  ok, e = pcall(rexx.routine('raise user x description "d" return 5'))
  T.eq(e.thrown, false)
  T.eq(e.description, "d")
  ok, e = pcall(rexx.routine("raise user x"))
  T.eq(e.description, nil, "a null description is none")
  T.eq(tostring(e), "Rexx condition USER X")
  ok, e = pcall(rexx.eval, "1 + 'a'")
  T.eq(e.thrown, false)
  T.eq(e.description, nil)
  ok, e = pcall(rexx.routine('throw syntax 40.1 array("BOOM")'))
  T.eq(e.code, "40.1")
  T.eq(e.thrown, true, "THROW SYNTAX")
  -- raised again by Lua (error(e)), it is thrown again in Rexx, past a level
  local relay = rexx.routine([[
    use arg f
    do
      call level f
    catch c = user badConfig
      return c~thrown c~description
    end
    return "none"
    level: use arg f; f~call; return]])
  T.eq(relay(function() local ok, e = pcall(rexx.routine('throw user badConfig description "missing key"')); error(e) end),
       "1 missing key")
end)

T.test("rexx.throw: Lua code throws a Rexx condition (topics/host-throw.md)", function()
  local relay = rexx.routine([[
    use arg f
    do
      call level f
    catch c = user badConfig
      return c~condition c~description c~thrown
    end
    return "none"
    level: use arg f; f~call; return]])
  T.eq(relay(function() rexx.throw("user badConfig", nil, "missing key") end), "USER BADCONFIG missing key 1")
  local errors = rexx.routine("use arg f; do; f~call; catch c = error; return c~rc c~description c~thrown; end")
  T.eq(errors(function() rexx.throw("error", 12, "cmd") end), "12 cmd 1")
  -- with no Rexx code running it is the Lua error alone
  local ok, e = pcall(rexx.throw, "user x", nil, "d", {1})
  T.ok(not ok)
  T.eq(getmetatable(e), "RexxError")
  T.eq(e.condition, "USER X")
  T.eq(e.description, "d")
  T.eq(e.thrown, true)
  T.eq(e.additional[1], 1)
  T.eq(tostring(e), "Rexx condition USER X: d")
  ok, e = pcall(rexx.throw, "syntax", "40.1", nil, {"BOOM"})
  T.eq(e.code, "40.1")
  T.eq(e.rc, 40)
  -- bad arguments, as THROW would not take them
  ok, e = pcall(rexx.throw, "user")
  T.ok(e:find("not a condition THROW accepts", 1, true), e)
  ok, e = pcall(rexx.throw, "notready", 3)
  T.ok(e:find("the NOTREADY condition has no rc", 1, true), e)
  ok, e = pcall(rexx.throw, "syntax", "x")
  T.ok(e:find("not an error code: 'x'", 1, true), e)
  ok, e = pcall(rexx.throw, "user x", nil, {})
  T.ok(e:find("the description is a string", 1, true), e)
end)

T.test("callbacks both ways, nested", function()
  function twice(f, v) return f(f(v)) end
  T.eq(rexx.eval(".lua~global('twice')~call(arg(1), 3)", rexx.routine("return arg(1) * 10")), 300)
  local depth = rexx.routine([[
    use arg n, again
    if n = 0 then return 0
    return 1 + again~call(n - 1, again)
  ]])
  T.eq(depth(20, depth), 20)
end)

T.test("coroutines", function()
  local co = coroutine.wrap(function(x)
    local y = coroutine.yield(rexx.eval("arg(1) * 2", x))
    return rexx.eval("arg(1) + 1", y)
  end)
  T.eq(co(5), 10)
  T.eq(co(41), 42)
  -- a Rexx object called from a coroutine
  local d = rexx.eval(".directory~new")
  local co2 = coroutine.create(function() d:put("v", "K"); coroutine.yield(); return d:at("K") end)
  coroutine.resume(co2)
  local _, v = coroutine.resume(co2)
  T.eq(v, "v")
end)

T.test("require 'oorexx' in Lua that Rexx runs: the running instance", function()
  T.eq(rexx.eval(".lua~eval(\"return require('oorexx') == ...\", arg(1))", rexx), true)
  T.eq(rexx.eval([[.LuaState~new~eval("return require('oorexx').eval('2 + 2')")]]), 4)
  T.eq(rexx.eval([[.LuaState~new~eval("return require('oorexx').interpreter")]]), nil)
end)

T.test("interpreter: other instances, with options, and close", function()
  local r = rexx.interpreter{rexx_path = {HERE, "/nonexistent"}, extensions = ".rex",
                             initial_address = "MINE"}
  T.eq(r.eval("address()"), "MINE")
  T.eq(r.eval("6 * 7"), 42)
  T.eq(r.eval(".lua~global('answer')"), 42)          -- the same Lua
  T.eq(r.run("hello", "there"), "hello there")       -- the extension
  local f = r.routine("return 'from r'")
  r.close()
  r.close()                                           -- harmless
  T.fails("closed", r.eval, "1")
  T.eq(f(), "from r")                                -- its objects live on (another instance runs them)
  T.fails("unknown option", rexx.interpreter, {rexxpath = "x"})
  T.fails("must be a string", rexx.interpreter, {rexx_path = {1}})
  local r2 = rexx.interpreter()
  T.fails("while its Rexx code is running", r2.eval, ".lua~eval('return (...)()', arg(1))", r2.close)
  r2.close()
end)

T.test("calls from Lua run in the instance that made the routine or object", function()
  local other = rexx.interpreter{initial_address = "OTHER"}
  local where = rexx.routine("return address()")
  local mine = rexx.routine(".local~mark = 'default'")
  mine()
  T.ok(rexx.eval("address()") ~= "OTHER")
  T.eq(where(), rexx.eval("address()"))
  T.eq(rexx.eval(".local~mark"), "default")
  T.eq(other.routine("return address()")(), "OTHER")
  T.eq(rexx.eval("arg(1)~'LUA.STATE' == .lua", {}), 1)
  other.close()
  T.eq(where(), rexx.eval("address()"))                 -- its instance is alive
end)

T.test("after a Lua error inside a call, the instance is not left busy", function()
  local r = rexx.interpreter()
  T.ok(not pcall(r.routine("x = 1 + 'a'")))
  local o = r.eval(".object~new")
  T.ok(not pcall(function() o:nosuchmessage() end))
  if _VERSION == "Lua 5.3" then                          -- 5.3 raises a finalizer's error in the allocation
    local f = r.routine("return .array~new(100000)~fill(1)")
    setmetatable({}, {__gc = function() error("finalizer failed") end})
    for _ = 1, 3 do pcall(f) end
  end
  r.close()                                              -- not "while its Rexx code is running"
  T.ok(true)
end)

T.test(".LuaState~new ignores its arguments", function()
  T.eq(rexx.eval(".LuaState~new(42)~eval('1 + 1')"), 2)
  T.eq(rexx.eval(".LuaState~new(.nil)~eval('1 + 1')"), 2)
end)

T.test("interpreter options are read raw (an __index never runs)", function()
  local opts = setmetatable({}, {__index = function() error("__index ran") end})
  local r = rexx.interpreter(opts)
  T.eq(r.eval("6 * 7"), 42)
  r.close()
end)

T.test("another Rexx thread cannot use the host's state; a state of its own, yes", function()
  T.eq(rexx.routine([[
    m = .Message~new(.lua, "EVAL", "I", "return 1")
    m~start
    m~wait
    if m~hasError then return m~errorCondition~message
    return "no error"
  ]])(), "Lua error: the LuaState of the Lua that runs ooRexx can only be used from that Lua's thread.")
  T.eq(rexx.routine([[
    m = .Message~new(.LuaState~new, "EVAL", "I", "return 6 * 7")
    m~start
    return m~result
  ]])(), 42)
end)

T.test("ADDRESS LUA runs in the host's state, in every instance", function()
  addressCount = 0
  T.eq(rexx.routine([[
    address lua 'addressCount = addressCount + 1'
    address lua 'return addressCount * 10'; r = result
    return rc r
  ]])(), "0 10")
  T.eq(addressCount, 1)
  local other = rexx.interpreter{initial_address = "LUA"}
  T.eq(other.routine("'addressCount = 100'; return rc")(), 0)
  T.eq(addressCount, 100)
  T.eq(other.routine([[
    do
      'error("boom")'
    catch c = error
      return rc c~additional~makeArray('0a'x)[1]
    end
    return "no ERROR"
  ]])(), "1 ADDRESS LUA:1: boom")
  other.close()
  T.eq(rexx.routine([[
    m = .Message~new(.Address, "RUN")
    m~start
    m~wait
    return m~result
    ::class Address
    ::method run class
      do
        address lua '1'
      catch c = failure
        return rc c~additional
      end
      return "no FAILURE"
  ]])(), "-2 the LuaState of the Lua that runs ooRexx can only be used from that Lua's thread")
  addressCount = nil
end)

T.test("command environments written in Lua: command_environments, add, remove (the core's)", function()
  local seen
  local function calc(command, ctx)
    seen = ctx
    local f = load("return " .. command)
    ctx:setVar("RESULT", f())
    return 0
  end
  local r = rexx.interpreter{command_environments = {calc = calc,
    LOG = function(command, ctx) ctx:setVar("LOGGED", command) end}}
  T.eq(r.routine("address calc '2^10'; return rc result")(), "0 1024.0")
  T.eq(r.routine("address log 'hi'; return rc logged")(), "0 hi")
  T.eq(seen:isValid(), 0, "the core's context, ended")
  T.ok(not pcall(seen.getVar, seen, "X"))
  -- add: the core's register, which stacks and gives back what it covers
  local covered = r.add_command_environment("calc", function(command) return #command end)
  T.eq(covered:handler(), calc, "the handler covered, a .LuaCommandHandler")
  T.eq(r.routine("address calc 'abcd'; return rc .CommandHandler~handlers('CALC')~items")(), "4 2", "stacked")
  T.eq(r.add_command_environment("NEW", function() return -1 end), nil, "nothing covered")
  T.eq(r.routine("address new 'x'; return rc")(), -1, "a new name, at run time; the sign raises nothing")
  -- remove: the core's deregister, which gives back what it removed
  local removed = r.remove_command_environment("calc")
  T.eq(type(removed:handler()), "function")
  T.eq(r.routine("address calc '2^3'; return rc result")(), "0 8.0", "the one below again")
  r.remove_command_environment("CALC")
  T.eq(r.routine([[
    do
      address calc 'x'
    catch failure
      return rc
    end
    return "no FAILURE"
  ]])(), 30)
  -- a Lua error in the handler: SYNTAX 98.900, a Lua error again back in Lua
  r.add_command_environment("BAD", function() error({code = 42}) end)
  local ok, e = pcall(r.routine("address bad 'x'"))
  T.ok(not ok)
  T.eq(type(e), "table"); T.eq(e.code, 42, "the error value itself, back in Lua")
  T.eq(r.routine([[
    do
      address bad 'x'
    catch c = syntax
      return c~code c~additional[2]~code
    end
    return "no SYNTAX"
  ]])(), "98.900 42")
  -- the module's default instance, and the core's errors (a Lua error here)
  rexx.add_command_environment("DOUBLE", function(command) return 2 * tonumber(command) end)
  T.eq(rexx.routine("address double 21; return rc")(), 42)
  rexx.remove_command_environment("DOUBLE")
  T.fails("98.956", rexx.remove_command_environment, "Double")  -- removed already
  T.fails("No command environment named \"NEVER\" is registered", r.remove_command_environment, "NEVER")
  T.fails("handler must be", rexx.add_command_environment, "X", nil)
  T.fails("handler must be", rexx.add_command_environment, "X", {})
  T.fails("93.911", rexx.add_command_environment, "", calc)
  T.fails("must be a function", rexx.interpreter, {command_environments = {X = 1}})
  T.fails("twice", rexx.interpreter, {command_environments = {x = calc, X = calc}})
  T.fails("must be a table", rexx.interpreter, {command_environments = "x"})
  -- another Rexx thread cannot run Lua of the host's state: SYNTAX
  T.eq(r.routine([[
    m = .Message~new(.Addresser, "RUN")
    m~start
    m~wait
    if m~hasError then return m~errorCondition~code m~errorCondition~message
    return "no error"
    ::class Addresser
    ::method run class
      address new 'x'
  ]])(), "98.900 Lua error: the LuaState of the Lua that runs ooRexx can only be used from that Lua's thread.")
  r.close()
end)

T.test(".LogicalWrapper: one class for every instance; isA holds across them", function()
  -- (oorexx-bridges topics/booleans.md: measured before the copy of
  -- boolean.cls went, 20/10/2026.)  The values cross by reference, in a
  -- Directory (a userdata in Lua).
  local src = [[
    use arg op, d
    if op = "class" then return .LogicalWrapper~identityHash
    if op = "made" then return .directory~new~~put(.LogicalWrapper~true, "T")~~put(.LogicalWrapper~false, "F")~~put(.json~true, "J")
    return d~t~isA(.LogicalWrapper) d~f~isA(.LogicalWrapper) d~j~isA(.LogicalWrapper) (d~t == .LogicalWrapper~true)
    ::requires "json.cls"
  ]]
  local a, b = rexx.interpreter{}, rexx.interpreter{}
  local ra, rb = a.routine(src), b.routine(src)
  T.eq(ra("class"), rb("class"), "the same class")
  local da, db = ra("made"), rb("made")
  T.eq(type(da), "userdata")
  T.eq(ra("isa", da), "1 1 1 1", "made in A, asked in A")
  T.eq(rb("isa", da), "1 1 1 1", "made in A, asked in B")
  T.eq(ra("isa", db), "1 1 1 1", "made in B, asked in A")
  T.eq(rb("isa", db), "1 1 1 1", "made in B, asked in B")
  T.eq(da:t(), true, "back in Lua, a boolean")
  T.eq(db:j(), true, "JSON's true too")
  a.close(); b.close()
end)

-- A Lua host need not have ooRexx's bin on its PATH (the module finds librexx
-- by its runpath, or LD_LIBRARY_PATH): lua.cls's ::requires "logicalwrapper.cls"
-- is found from where librexx is (docs/design.md, *Lua → ooRexx*).  Linux and
-- macOS: on Windows the module needs rexx.dll's folder on the PATH to load.
if package.config:sub(1, 1) == "/" then
  T.test("a host without ooRexx's bin on its PATH, in a folder of its own", function()
    local dir = os.tmpname()
    os.remove(dir)
    T.ok(os.execute("mkdir -p '" .. dir .. "'"))
    local f = assert(io.open(dir .. "/child.lua", "w"))
    f:write([[
      local rexx = require "oorexx"
      local r = rexx.interpreter{}
      print(rexx.eval(".LogicalWrapper~true") == true, r.eval("6 * 7"))
      r.close()
    ]])
    f:close()
    local keep = {}                                    -- PATH without ooRexx's bin
    for e in (os.getenv("PATH") or ""):gmatch("[^:]+") do
      local x = io.open(e .. "/rexx", "rb")
      if x then x:close() else keep[#keep + 1] = e end
    end
    local lua = os.getenv("ORXLUA_LUA") or arg[-1]
    local cmd = string.format("cd '%s' && env -u REXX_PATH PATH='%s' '%s' child.lua > out.txt 2>&1",
                              dir, table.concat(keep, ":"), lua)
    os.execute(cmd)
    local o = assert(io.open(dir .. "/out.txt", "rb"))
    local out = o:read("a")
    o:close()
    os.execute("rm -rf '" .. dir .. "'")
    T.eq(out, "true\t42\n")
  end)
end
if package.config:sub(1, 1) == "\\" then
  -- Windows: without rexx.dll's folder on the PATH the module cannot load
  -- (rexx.dll is found by the DLL search): a Lua error, not a crash
  T.test("Windows: a host without ooRexx's bin on its PATH gets a Lua error", function()
    local dir = os.getenv("TEMP") .. "\\orxlua-nopath"
    os.execute('mkdir "' .. dir .. '" 2>nul')
    local f = assert(io.open(dir .. "\\child.lua", "w"))
    f:write([[
      local ok, e = pcall(require, "oorexx")
      print(ok, ok and "" or (tostring(e):find("oorexx", 1, true) and "about oorexx" or tostring(e)))
    ]])
    f:close()
    local keep = {}
    for e in (os.getenv("PATH") or ""):gmatch("[^;]+") do
      local x = io.open(e .. "\\rexx.dll", "rb")
      if x then x:close() else keep[#keep + 1] = e end
    end
    local lua = os.getenv("ORXLUA_LUA") or arg[-1]
    os.execute(string.format('cd /d "%s" && set "PATH=%s" && "%s" child.lua > out.txt 2>&1',
                             dir, table.concat(keep, ";"), lua))
    local o = assert(io.open(dir .. "\\out.txt", "rb"))
    local out = o:read("a")
    o:close()
    T.eq((out:gsub("\r", "")), "false\tabout oorexx\n")
  end)
end

T.test("a SIGNAL past Lua: Rexx -> Lua -> a Rexx method that raises, many times", function()
  -- the Rexx routine traps what its call of a Lua function raised further in
  -- (docs/design.md, *Errors*); Lua stays sound
  local f = rexx.routine([[
    use arg go, o
    if \arg(1, "E") then return .Raiser~new        -- (the class is this routine's)
    signal on user x
    go~call(o)
    return "not trapped"
    x: return condition('O')~description
    ::class Raiser public
    ::method boom
      raise user x description "d" return 7
  ]])
  local o = f()
  local function go(obj) return obj:boom() end
  for i = 1, 300 do
    local r = f(go, o)
    if r ~= "d" then T.eq(r, "d", "at " .. i) break end
  end
  T.eq(f(go, o), "d")
  T.eq(rexx.eval("6 * 7"), 42, "Rexx and Lua still work")
  local function depth(n) if n == 0 then return 0 end return 1 + depth(n - 1) end
  T.eq(depth(100), 100)
end)

T.test("ADDRESS LUA ... WITH, in the host's state and in another instance", function()
  local before = print
  T.eq(rexx.routine([[
    in.0 = 2; in.1 = "3"; in.2 = "4"
    address lua 'local s = 0 for l in io.lines() do s = s + tonumber(l) end print("sum", s)' -
      with input stem in. output stem out.
    return rc out.0 out.1
  ]])(), "0 1 sum\t7")
  T.eq(print, before, "print is Lua's again")
  local other = rexx.interpreter{initial_address = "LUA"}
  T.eq(other.routine([[
    address lua 'io.write("a"); io.stderr:write("e\n"); io.write("b\n")' with output stem o. error stem e.
    return o.1 e.1
  ]])(), "ab e")
  other.close()
  T.eq(print, before)
end)

T.done()
