--
-- IAConversationAssets.lua — mod-relative file paths used by the conversation and phone layer.
--
-- The GIANTS TestRunner resolves file references only from text files up to ~180 KB, so paths that
-- appear exclusively in the larger IAConversation.lua are reported as "unused file". Keeping those
-- literals in this small module keeps them visible to the release check (helper/Build-ModZip.ps1).
--
IAConversationAssets = {}

--- GUI definition of the in-world conversation subtitle dialog.
IAConversationAssets.DIALOG_XML = "lib/gui/IAConversationDialog.xml"

--- UI sound played when a standalone phone call is hung up (button, ESC, or tree end).
IAConversationAssets.HANG_UP_SOUND = "sound/hang_up.ogg"

--- Looping ambient noise of a standalone phone call; one file is picked at random per call.
IAConversationAssets.PHONE_BACKGROUND_SOUNDS = { "sound/phone_background_1.ogg", "sound/phone_background_2.ogg" }
