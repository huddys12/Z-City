-- Vomit System Configuration
-- Customize vomit appearance and behavior

hg.vomitConfig = hg.vomitConfig or {}
hg.vomitConfig.enabled = CreateClientConVar("hg_vomit_enabled", 0, true, false, "Enable custom vomit mode (0=blood, 1=vomit)")
hg.vomitConfig.particleColor = Color(180, 140, 60, 255) -- Default yellowish-green vomit color (RGB)
hg.vomitConfig.vomitDecal = "Normal.Blood1" -- Decal to use for vomit splat

-- Create a special vomit particle material
local vomitMat = CreateMaterial("vomit_particle", "Sprite", {
	["$translucent"] = 1,
	["$vertexalpha"] = 1,
	["$vertexcolor"] = 1
})
-- You can modify the texture here if needed
vomitMat:SetTexture("$basetexture", Material("decals/blood1"):GetTexture("$basetexture"))

-- Store the original addBloodPart function
local originalAddBloodPart = hg.addBloodPart

-- Create a new function for adding vomit particles
function hg.addVomitPart(pos, vel, mat, w, h, owner)
	if LocalPlayer():GetNetVar("disappearance", nil) or (IsValid(owner) and owner:GetNetVar("disappearance", nil)) then return end

	local vecZero = Vector(0, 0, 0)
	pos = pos + vecZero
	vel = vel + vecZero

	local pos2 = Vector()
	pos2:Set(pos)

	if not hg.vomitparticles then hg.vomitparticles = {} end
	if #hg.vomitparticles > 200 then table.remove(hg.vomitparticles, 1) end
	
	-- Store vomit particle with flag to identify it later
	hg.vomitparticles[#hg.vomitparticles + 1] = {pos, pos2, vel, vomitMat or mat, w or 2, h or 2, CurTime(), isVomit = true, owner = owner, start_velocity = IsValid(owner) and owner:GetVelocity() or Vector()}
end

-- Override the addBloodPart function to use vomit particles for vomit
function hg.addBloodPart(pos, vel, mat, w, h, artery, kishki, owner)
	-- Check if we should use vomit instead of blood
	if hg.vomitConfig.enabled:GetBool() and artery == false and kishki == false then
		-- This is a vomit particle (not arterial, not kishki)
		return hg.addVomitPart(pos, vel, vomitMat, w, h, owner)
	end
	
	-- Otherwise use original blood particle
	return originalAddBloodPart(pos, vel, mat, w, h, artery, kishki, owner)
end

-- Add vomit particle rendering hook
if not bloodparticles_hook then bloodparticles_hook = {} end

bloodparticles_hook[5] = function(anim_pos, mul)
	if not hg.vomitparticles then hg.vomitparticles = {} end
	
	local int = (ConVarExists("hg_blood_draw_distance") and GetConVar("hg_blood_draw_distance") or CreateClientConVar("hg_blood_draw_distance", 1024, true, nil, "distance to draw blood", 0, 4096)):GetInt()
	local pos = LocalPlayer():EyePos()
	local dstsqr = int * int
	local lplypos = LocalPlayer():EyePos()
	local lplyang = LocalPlayer():EyeAngles():Forward()
	
	for i = 1, #hg.vomitparticles do
		local part = hg.vomitparticles[i]
		if not part then continue end
		if (pos - lplypos):Dot(lplyang) < 0 then continue end
		if (part[2] - pos):LengthSqr() > dstsqr then continue end
		
		local drawPos = LerpVector(anim_pos, part[2], part[1])
		local light1 = render.GetLightColor(drawPos)
		local light2 = render.ComputeLighting(drawPos, vector_up * 1)
		local light3 = render.ComputeDynamicLighting(drawPos, vector_up * 1)
		
		local light = (light1 + light2 + light3) * 3
		
		render.SetMaterial(part[4])
		local drawColor = Color(
			math.min(hg.vomitConfig.particleColor.r * light[1], 255),
			math.min(hg.vomitConfig.particleColor.g * light[1], 255),
			math.min(hg.vomitConfig.particleColor.b * light[1], 255),
			255
		)
		render.DrawSprite(drawPos, part[5], part[6], drawColor)
	end
end

-- Update vomit particles (gravity and collision)
bloodparticles_hook[6] = function(mul)
	if not hg.vomitparticles then hg.vomitparticles = {} end
	
	local grav = (GetConVar("sv_gravity"):GetInt() or 800) / 10
	local time = CurTime()
	local gravvec = Vector(0, 0, -40) * mul * math.max(0, grav)
	local vecZero = Vector(0, 0, 0)
	local radius = 20000
	local radiusSqr = radius * radius
	
	local tr = {
		collisiongroup = COLLISION_GROUP_NONE
	}
	
	for i = #hg.vomitparticles, 1, -1 do
		local part = hg.vomitparticles[i]
		if not part then table.remove(hg.vomitparticles, i) continue end
		
		local pos = part[1]
		local posSet = part[2]
		
		tr.start = posSet
		tr.endpos = tr.start + part[3] * mul
		
		local result = util.TraceLine(tr)
		local hitPos = result.HitPos
		
		if radiusSqr < hitPos:LengthSqr() then table.remove(hg.vomitparticles, i) continue end
		
		-- Check if in water
		if bit.band(util.PointContents(hitPos), CONTENTS_WATER) == CONTENTS_WATER then
			table.remove(hg.vomitparticles, i)
			continue
		end
		
		-- Timeout
		if time - part[7] >= 30 then
			table.remove(hg.vomitparticles, i)
			continue
		end
		
		-- Hit world
		if result.Hit and result.Entity:IsWorld() then
			table.remove(hg.vomitparticles, i)
			-- Place vomit decal
			util.Decal(hg.vomitConfig.vomitDecal, result.HitPos + result.HitNormal, result.HitPos - result.HitNormal, part.owner)
			sound.Play("homigrad/blooddrip" .. math.random(1, 4) .. ".wav", result.HitPos, math.random(10, 60), math.random(80, 120))
			continue
		end
		
		-- Apply gravity
		part[3]:Add(gravvec)
		pos:Set(posSet + part.start_velocity * mul)
		posSet:Set(tr.start + part[3] * mul + part.start_velocity * mul)
	end
end

-- Console command to change vomit color
concommand.Add("hg_vomit_color", function(ply, cmd, args)
	if #args < 3 then
		print("Usage: hg_vomit_color <r> <g> <b> [a]")
		print("Example: hg_vomit_color 180 140 60 (yellowish-green)")
		print("Current color: R=" .. hg.vomitConfig.particleColor.r .. " G=" .. hg.vomitConfig.particleColor.g .. " B=" .. hg.vomitConfig.particleColor.b)
		return
	end
	
	local r = tonumber(args[1]) or 180
	local g = tonumber(args[2]) or 140
	local b = tonumber(args[3]) or 60
	local a = tonumber(args[4]) or 255
	
	r = math.Clamp(r, 0, 255)
	g = math.Clamp(g, 0, 255)
	b = math.Clamp(b, 0, 255)
	a = math.Clamp(a, 0, 255)
	
	hg.vomitConfig.particleColor = Color(r, g, b, a)
	print("Vomit color changed to: R=" .. r .. " G=" .. g .. " B=" .. b)
end)

-- Console command to change vomit decal
concommand.Add("hg_vomit_decal", function(ply, cmd, args)
	if #args < 1 then
		print("Usage: hg_vomit_decal <decal_name>")
		print("Examples: Normal.Blood1, Normal.Blood2, Blood, Arterial.Blood1")
		print("Current decal: " .. hg.vomitConfig.vomitDecal)
		return
	end
	
	hg.vomitConfig.vomitDecal = args[1]
	print("Vomit decal changed to: " .. args[1])
end)

-- Command to toggle vomit mode
concommand.Add("hg_vomit_toggle", function(ply, cmd, args)
	local newState = not hg.vomitConfig.enabled:GetBool()
	hg.vomitConfig.enabled:SetBool(newState)
	print("Vomit mode: " .. (newState and "ENABLED (custom color)" or "DISABLED (blood)"))
end)

-- Clean up vomit particles on map cleanup
hook.Add("PostCleanupMap", "removeVomitParticles", function()
	hg.vomitparticles = {}
end)

print("=== Vomit System Loaded ===")
print("Commands:")
print("  hg_vomit_toggle - Toggle between blood and vomit mode")
print("  hg_vomit_color <r> <g> <b> - Set vomit color (0-255 each)")
print("  hg_vomit_decal <name> - Set vomit decal")
print("  hg_vomit_enabled 1/0 - Enable/disable vomit mode (console variable)")
print("============================")
