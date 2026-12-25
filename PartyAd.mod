<?xml version="1.0" encoding="UTF-8"?>
<ModuleFile xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<UiMod name="PartyAd" version="0.3.8" date="2026-12-25">
    <Author name="Wholdar" email="no@way" />
    <VersionSettings gameVersion="1.4.8" windowsVersion="1.0" savedVariablesVersion="1.0" />
    <Description text="Find a party or recruit for your own. Choose roles and activities, manage your party note and post in LFG." />

    <WARInfo>
        <Categories>
            <Category name="GROUPING" />
        </Categories>
    </WARInfo>

    <Dependencies>
        <Dependency name="LibSlash"/>
        <Dependency name="EASystem_Strings"/>
    </Dependencies>

    <Files>
        <File name="PartyAdCore.lua"/>
        <File name="PartyAdMinimums.lua"/>
        <File name="PartyAdAutoInviter.lua"/>
        <File name="PartyAdFinderProtocol.lua"/>
        <File name="PartyAdExperience.lua"/>
        <File name="PartyAdFinderDirectory.lua"/>
        <File name="PartyAdFinderParty.lua"/>
        <File name="PartyAdFinderFormation.lua"/>
        <File name="PartyAdFinder.lua"/>
        <File name="PartyAdFinderChannel.lua"/>
        <File name="PartyAdFinderMembers.lua"/>
        <File name="PartyAdCommands.lua"/>
        <File name="PartyAdLifecycle.lua"/>
        <File name="PartyAdWindow.xml"/>
    </Files>

    <SavedVariables>
        <SavedVariable name="PartyAd.saved"/>
    </SavedVariables>

    <OnInitialize>
        <CallFunction name="PartyAd.Initialize"/>
        <CreateWindow name="PartyAdLauncher" show="false"/>
        <CreateWindow name="PartyAdMini" show="false"/>
        <CreateWindow name="PartyAdFinderWindow" show="false"/>
        <CreateWindow name="PartyAdWindow" show="false"/>
        <CreateWindow name="PartyAdMessageWindow" show="false"/>
    </OnInitialize>

    <OnShutdown>
        <CallFunction name="PartyAd.Shutdown"/>
    </OnShutdown>
</UiMod>
</ModuleFile>
