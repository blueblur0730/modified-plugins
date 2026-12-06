#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <geoip>
#include <log4sp>	// requires at least log4sp 2.0.0+

#undef	REQUIRE_PLUGIN
#include <log4sp/registry>
#define REQUIRE_PLUGIN

#define TEAM_UNASSIGNED 0
#define TEAM_SPECTATOR 1
#define TEAM_SURVIVOR 2
#define TEAM_INFECTED 3

#define LOGGER_NAME "savechat"
#define CONFIG_PATH "configs/savechat.cfg"

ConVar g_hHostport = null;
bool g_bIsIdling[MAXPLAYERS + 1] = { false, ... };
Logger g_hLogger = null;

#define PLUGIN_VERSION "r1.6.0"	// 1.3 reworked.

public Plugin myinfo = 
{
	name = "[Any] SaveChat",	// yeah sure it is any, but im lazy to change the team name so you might need to change it yourself >.<
	author = "citkabuto, sorallll, blueblur",	/* Extentsion: Log for SourcePawn by F1F88*/
	description = "Records player chat messages to a file",
	version = PLUGIN_VERSION,
	url = "https://github.com/blueblur0730/modified-plugins"
}

public void OnPluginStart()
{
	CreateConVar("sm_savechat_version", PLUGIN_VERSION, "Plugin version", FCVAR_DONTRECORD | FCVAR_NOTIFY);
	g_hHostport = FindConVar("hostport");

	g_hLogger = CreateLoggerOrFailed(LOGGER_NAME);

	HookEvent("round_end", Event_RoundEnd, EventHookMode_PostNoCopy);
	HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
	HookEvent("player_disconnect", Event_PlayerDisconnect, EventHookMode_Pre);
	HookEvent("player_bot_replace", Event_OnSwitchIdling, EventHookMode_Post);	// go idle
	HookEvent("bot_player_replace", Event_OnSwitchIdling, EventHookMode_Post);	// leave idle

	char sPath[128];
	KeyValues kv = new KeyValues("Commands");
	BuildPath(Path_SM, sPath, sizeof(sPath), CONFIG_PATH);
	if (kv.ImportFromFile(sPath))
	{
		int count = 1;
		char sCommand[64];
		if (kv.GotoFirstSubKey(false))
		{
			do
			{
				kv.GetString(NULL_STRING, sCommand, sizeof(sCommand));
				AddCommandListener(CommandListener, sCommand);
				count++;
			}
			while (kv.GotoNextKey(false));
		}
	}
	else
	{
		delete kv;
		LoggerCloseAndDelete(g_hLogger);
		SetFailState("Failed to load config file \""...CONFIG_PATH..."\".");
	}

	delete kv;

#if !defined LOG4SP_HEADER_ONLY
	g_hLogger.Info("--- [Any] SaveChat " ... PLUGIN_VERSION ... " Loaded. ---");
#else
	g_hLogger.Info("--- [Any] SaveChat " ... PLUGIN_VERSION ... " (Header Only) Loaded. ---");
#endif
}

public void OnAllPluginsLoaded()
{
	// 尝试注册到 log4sp_manager 以便后续通过用户菜单, 控制台指令管理。
	if (!LoggerRegistry.IsAvailable())
		g_hLogger.Warn("The plugin log4sp_manager is unavailable.");
	else
		LoggerRegistry.Instance().RegisterOrReplaceLogger(g_hLogger);
}

public void OnPluginEnd()
{
	// Header Only 存在 Handle 权限问题，即使 Clone Logger/Sink 也无法继续使用。
	// 因此 log4sp_manager (仅 Header Only) 会在插件卸载时 Drop 此插件注册的 Logger。
	// 
	// 从注册的目的性出发 (方便运行时管理插件日志)，插件卸载后 logger 似乎也没有存在的意义。
	// 同时为了保持双实现一致性，在此处手动 Drop Logger。
	// 
	// 另一个好处是创建 Logger 时不必考虑 Registry 中是否已注册同名 Logger，
	// 因为每次都会用新创建的 Logger 覆盖。
	if (LoggerRegistry.IsAvailable())
		LoggerRegistry.Instance().Drop(LOGGER_NAME);

	if (g_hLogger) LoggerCloseAndDelete(g_hLogger);
}

public void OnMapStart()
{
	StartOrEndPhrase(true);
}

public void OnMapEnd()
{
	StartOrEndPhrase(false);
}

void StartOrEndPhrase(bool bMapStatus)
{
	char sMap[128];
	GetCurrentMap(sMap, sizeof(sMap));

	g_hLogger.Info("--=================================================================--");
	g_hLogger.InfoF("--- %s: %s ---", bMapStatus ? "Map Started" : "Map Ended", sMap);
	g_hLogger.Info("--=================================================================--");
}

public void OnClientPostAdminCheck(int client)
{
	if (IsFakeClient(client))
		return;

	char sCountry[3];
	char sPlayerIP[32];

	if (!GetClientIP(client, sPlayerIP, sizeof(sPlayerIP), true)) 
		strcopy(sCountry, sizeof(sCountry), "N/A");
	else 
	{
		if (!GeoipCode2(sPlayerIP, sCountry)) 
			strcopy(sCountry, sizeof(sCountry), "N/A");
	}

	g_hLogger.InfoF("---[%s] %L Joined the Game (%s)---", sCountry, client, sPlayerIP);
}

Action CommandListener(int client, char[] command, int argc)
{
	if (client > MaxClients)
		return Plugin_Continue;

	if (client > 0 && !IsClientInGame(client))
		return Plugin_Continue;

	static char sTeamName[12];
	static char sMessage[255];

	if (client > 0 && !g_bIsIdling[client]) 
		GetTeamNameEx(GetClientTeam(client), sTeamName, sizeof(sTeamName));

	GetCmdArgString(sMessage, sizeof(sMessage));
	StripQuotes(sMessage);

	g_hLogger.InfoF("[%s] %N: [%s] %s",
			!client ? "Console" : (g_bIsIdling[client] ? "Idle" : sTeamName),
			client,
			command,
			sMessage);

	return Plugin_Continue;
}

void Event_OnSwitchIdling(Event hEvent, const char[] name, bool dontBroadcast)
{
	bool bBotReplaced = (!strncmp(name, "b", 1));
	int replacee = bBotReplaced ? GetClientOfUserId(hEvent.GetInt("bot")) : GetClientOfUserId(hEvent.GetInt("player"));
	int replacer = bBotReplaced ? GetClientOfUserId(hEvent.GetInt("player")) : GetClientOfUserId(hEvent.GetInt("bot"));

	if (replacee <= 0 || replacee > MaxClients)
		return;

	if (replacer <= 0 || replacer > MaxClients)
		return;

	if (!IsClientInGame(replacee) || !IsClientInGame(replacer))
		return;

	bBotReplaced ? (g_bIsIdling[replacer] = false) : (g_bIsIdling[replacee] = true);
}

void Event_RoundEnd(Event event, const char[] name, bool dontBroadcast)
{
	RoundStartedOrEnded(false);
}

void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
	RoundStartedOrEnded(true);
}

void RoundStartedOrEnded(bool bRound)
{
	char sMap[255];
	GetCurrentMap(sMap, sizeof(sMap));

	g_hLogger.Info("--=================================================================--");
	g_hLogger.InfoF("--- %s: %s ---", bRound ? "Round Started" : "Round Ended", sMap);
	g_hLogger.Info("--=================================================================--");
}

void Event_PlayerDisconnect(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client <= 0 || client > MaxClients || IsFakeClient(client))
		return;

	char sMessage[255];
	event.GetString("reason", sMessage, sizeof(sMessage));
	g_hLogger.InfoF("---%L Left the game (reason: %s)---", client, sMessage);
}

void GetTeamNameEx(int team, char[] szName, int iMaxLen)
{
	switch (team)
	{
		case TEAM_UNASSIGNED:
			strcopy(szName, iMaxLen, "Unassigned");
		case TEAM_SPECTATOR:
			strcopy(szName, iMaxLen, "Spectator");
		case TEAM_SURVIVOR:
			strcopy(szName, iMaxLen, "Survivor");
		case TEAM_INFECTED:
			strcopy(szName, iMaxLen, "Infected");
	}
}

/**
 * log4sp 接收到参数无效时会 ReportError；
 * OnPluginStart 期间 ThrowError 会使插件被标记为 failed；
 * 因此必须在 OnPluginStart 内使用此方法。
 */
Logger CreateLoggerOrFailed(const char[] name)
{
	char path[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, path, sizeof(path), "logs/savechat/savechat[%%d-%%m-%%y].log");

	Logger logger = new Logger(name);
	logger.AddSinkAndClose(new DailyFileSink(path, _, _, _, _, null, DailyFilePortCalculator));

#if defined DEBUG || defined _DEBUG
	// 调试模式不考虑性能。
	logger.AddSinkAndClose(new ServerConsoleSink());
	logger.SetLevel(LogLevel_Trace);		// 记录所有日志
	logger.SetFlushLevel(LogLevel_Trace);	// 全部立即刷写
#else
	// 非调试模式需要保证性能。
	logger.SetLevel(LogLevel_Info);			// 仅记录 Info 或更高级别日志 (默认)
	logger.SetFlushLevel(LogLevel_Info);	// 仅立即刷写 Info 或更高级别日志
#endif

	// 自定义 Pattern (Header Only 模式下无效)
	logger.SetPattern("[%Y-%m-%d %H:%M:%S.%e] [%n] %v");
	return logger;
}

void DailyFilePortCalculator(char[] filename, int maxlen, LOG4SP_CONST_ES Long timestamp)
{
	char buffer[PLATFORM_MAX_PATH];
	int extIndex = FindCharInString(filename, '.', true);

	// no valid extension found
	if (extIndex <= 0 || extIndex == strlen(filename) - 1)
	{
		FormatEx(buffer, sizeof(buffer), "%s-port[%d]", filename, g_hHostport.IntValue);
		FormatTime(filename, maxlen, buffer, timestamp.Low());
		return;
	}

	// treat cases like "/etc/rc.d/somelogfile or "/abc/.hiddenfile"
	int folderIndex = FindCharInString(filename, '/', true);
	if (folderIndex == -1)
		folderIndex = FindCharInString(filename, '\\', true);

	if (folderIndex != -1 && folderIndex >= extIndex - 1)
	{
		FormatEx(buffer, sizeof(buffer), "%s-port[%d]", filename, g_hHostport.IntValue);
		FormatTime(filename, maxlen, buffer, timestamp.Low());
		return;
	}

	filename[extIndex] = '\0';
	FormatEx(buffer, sizeof(buffer), "%s-port[%d].%s", filename, g_hHostport.IntValue, filename[extIndex + 1]);
	FormatTime(filename, maxlen, buffer, timestamp.Low());
}
