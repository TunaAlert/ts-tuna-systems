peripheral.find("redstone_relay").setAnalogOutput("top", 15)
shell.run("/programs/ts.lua upgrade")
shell.run("flight-controller.lua")