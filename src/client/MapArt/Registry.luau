--!strict

local PixelSheet = require("@game/ReplicatedStorage/Shared/Maps/PixelSheet")

local manifests: { [string]: { PixelSheet.ArtSheet } } = {
	ctf_vesper = require("../VesperData/Manifest") :: { PixelSheet.ArtSheet },
	koth_bloodmoon_reborn = require("./koth_bloodmoon_reborn/Manifest") :: { PixelSheet.ArtSheet },
	ctf_conflict = require("./ctf_conflict/Manifest") :: { PixelSheet.ArtSheet },
	dkoth_kulay = require("./dkoth_kulay/Manifest") :: { PixelSheet.ArtSheet },
	cp_docking_v2 = require("./cp_docking_v2/Manifest") :: { PixelSheet.ArtSheet },
}

local Registry = {}

function Registry.get(artId: string): { PixelSheet.ArtSheet }?
	return manifests[artId]
end

return Registry
