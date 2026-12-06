#if defined __confogl_logging_included
	#endinput
#endif
#define __confogl_logging_included

#define LOGFILE_PATH			 "/logs/confogl_system/"
#define PLUGIN_TAG				 "Confogl"
#define PLUGIN_TAG_SERVERCONSOLE "Confogl_console"

// we want them seperately output the stream on the same log level.
Logger g_hLogger = null;

static ConVar
	 g_hCvarDebugConVar = null;

void LG_OnPluginStart()
{
	char path[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, path, sizeof(path), LOGFILE_PATH ... "log-[%%d-%%m-%%y].log");

	DailyFileSink dailyFileSink = new DailyFileSink(path, _, _, _, _, null, DailyFilePortCalculator);
	ServerConsoleSink serverConsoleSink = new ServerConsoleSink();

	g_hLogger = new Logger(PLUGIN_TAG);
	g_hLogger.AddSink(dailyFileSink);
	g_hLogger.AddSink(serverConsoleSink);

#if defined DEBUG || defined _DEBUG
	dailyFileSink.SetLevel(LogLevel_Trace);
	serverConsoleSink.SetLevel(LogLevel_Trace);
	g_hLogger.SetLevel(LogLevel_Trace);
	g_hLogger.SetFlushLevel(LogLevel_Trace);
#else
	dailyFileSink.SetLevel(LogLevel_Debug);
	serverConsoleSink.SetLevel(LogLevel_Info);
	g_hLogger.SetLevel(LogLevel_Info);
	g_hLogger.SetFlushLevel(LogLevel_Info);
#endif

	SinkCloseAndDelete(dailyFileSink);
	SinkCloseAndDelete(serverConsoleSink);

	// 自定义 Pattern (Header Only 模式下无效)
	g_hLogger.SetPattern("[%Y-%m-%d %H:%M:%S.%e] [%n] %v");

	/* ------- Setup ConVar ------- */
	g_hCvarDebugConVar = CreateConVarEx("debug", "0", "Turn on debug logging in all confogl modules", _, true, 0.0, true, 1.0);
	g_hCvarDebugConVar.AddChangeHook(OnDebugChange);

#if !defined LOG4SP_HEADER_ONLY
	g_hLogger.Info("--- [L4D2] Confogl System " ... PLUGIN_VERSION ... " Loaded. ---");
#else
	g_hLogger.Info("--- [L4D2] Confogl System " ... PLUGIN_VERSION ... " (Header Only) Loaded. ---");
#endif
}

void LG_OnAllPluginsLoaded()
{
	if (!LoggerRegistry.IsAvailable())
		g_hLogger.Warn("The plugin log4sp_manager is unavailable.");
	else
		LoggerRegistry.Instance().RegisterOrReplaceLogger(g_hLogger);
}

void LG_OnPluginEnd()
{
	if (LoggerRegistry.IsAvailable())
		LoggerRegistry.Instance().Drop(PLUGIN_TAG);

	if (g_hLogger) LoggerCloseAndDelete(g_hLogger);
}

static void OnDebugChange(ConVar hConVar, const char[] sOldValue, const char[] sNewValue)
{
	hConVar.BoolValue ? g_hLogger.SetLevel(LogLevel_Debug) : g_hLogger.SetLevel(LogLevel_Info);
}

void DailyFilePortCalculator(char[] filename, int maxlen, LOG4SP_CONST_ES Long timestamp)
{
	static ConVar hostport = null;
	if (!hostport)
		hostport = FindConVar("hostport");

	char buffer[PLATFORM_MAX_PATH];
	int extIndex = FindCharInString(filename, '.', true);

	// no valid extension found
	if (extIndex <= 0 || extIndex == strlen(filename) - 1)
	{
		FormatEx(buffer, sizeof(buffer), "%s-port[%d]", filename, hostport.IntValue);
		FormatTime(filename, maxlen, buffer, timestamp.Low());
		return;
	}

	// treat cases like "/etc/rc.d/somelogfile or "/abc/.hiddenfile"
	int folderIndex = FindCharInString(filename, '/', true);
	if (folderIndex == -1)
		folderIndex = FindCharInString(filename, '\\', true);

	if (folderIndex != -1 && folderIndex >= extIndex - 1)
	{
		FormatEx(buffer, sizeof(buffer), "%s-port[%d]", filename, hostport.IntValue);
		FormatTime(filename, maxlen, buffer, timestamp.Low());
		return;
	}

	filename[extIndex] = '\0';
	FormatEx(buffer, sizeof(buffer), "%s-port[%d].%s", filename, hostport.IntValue, filename[extIndex + 1]);
	FormatTime(filename, maxlen, buffer, timestamp.Low());
}
