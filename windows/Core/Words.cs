using System.Globalization;

namespace ClaudeChats;

/// <summary>All the words of the interface, in English or Russian, as Windows itself is.</summary>
public static class Words
{
    public static bool Russian { get; set; } = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ru";

    private static string In(string english, string russian) => Russian ? russian : english;

    // The chats

    public static string NameOf(Chat chat) => chat.Title.Length == 0 ? In("Untitled", "Без названия") : chat.Title;

    public static string LineOf(Chat chat) => chat.State switch
    {
        ChatState.Waiting when chat.Need == ChatNeed.Failure =>
            chat.Detail is { } how ? In($"Error: {how}", $"Ошибка: {how}") : In("Stopped with an error", "Остановился с ошибкой"),
        ChatState.Waiting => In("Waiting: ", "Ждёт вас: ") + (chat.Detail ?? chat.Need switch
        {
            ChatNeed.Permission => In("needs permission", "нужно разрешение"),
            ChatNeed.PlanReview => In("review the plan", "проверьте план"),
            _ => In("needs your answer", "нужен ответ"),
        }),
        ChatState.Working => (chat.Detail ?? In("Working", "Работает")) + "…",
        ChatState.Done => chat.Detail ?? In("Reply is ready", "Ответ готов"),
        _ => In("Idle", "Свободен"),
    };

    /// <summary>For a screen reader: everything that the row shows, also what it shows by color only.</summary>
    public static string Spoken(Chat chat)
    {
        List<string> parts = [NameOf(chat), LineOf(chat)];
        if (chat.CloudSession != null) parts.Insert(1, In("in the cloud", "в облаке"));
        if (chat is { State: ChatState.Working, Step: { } step, Total: { } total }) parts.Add(In($"Step {step} of {total}", $"Шаг {step} из {total}"));
        if (chat.Detail != null && chat.State == ChatState.Working) parts.Add(In("working", "в работе"));
        if (chat.Detail != null && chat.State == ChatState.Done) parts.Add(In("done", "готово"));
        return string.Join(", ", parts);
    }

    /// <summary>Counts every second while the chat works; otherwise says how long ago it changed.</summary>
    public static string TimeOf(Chat chat, DateTimeOffset now)
    {
        var time = now > chat.Since ? now - chat.Since : TimeSpan.Zero;
        if (chat.State == ChatState.Working)
        {
            return time.TotalHours < 1 ? $"{time.Minutes}:{time.Seconds:00}" : $"{(int)time.TotalHours}:{time.Minutes:00}:{time.Seconds:00}";
        }
        return time.TotalMinutes < 1 ? In("now", "сейчас")
            : time.TotalHours < 1 ? time.Minutes + In("m", "м")
            : time.TotalDays < 1 ? time.Hours + In("h", "ч")
            : time.Days + In("d", "д");
    }

    public static string Chats(int n)
    {
        if (!Russian) return n == 1 ? "1 chat" : $"{n} chats";
        return (n % 10, n % 100) switch
        {
            (_, >= 11 and <= 14) => $"{n} чатов",
            (1, _) => $"{n} чат",
            ( >= 2 and <= 4, _) => $"{n} чата",
            _ => $"{n} чатов",
        };
    }

    public static string NoChats => In("No open chats", "Нет открытых чатов");
    public static string NoClaudeApp => In("The Claude app did not open. Is it installed?", "Приложение Claude не открылось. Оно установлено?");

    // The app

    public static string AppName => In("Claude Chats", "Чаты Claude");
    public static string Tooltip(string? shortcut) => In("Claude Code chats", "Чаты Claude Code") + (shortcut is null ? "" : $" ({shortcut})");
    public static string SettingsItem => In("Settings…", "Настройки…");
    public static string Quit => In("Quit", "Завершить");

    // The settings

    public static string OpenNow(int n) => In($"Open now: {Chats(n)}", $"Сейчас открыто: {Chats(n)}");
    public static string Hint => In(
        "The list of chats slides out on the right when you press the shortcut or click the spark in the notification area. If you don't see the spark, click the ^ arrow there and drag it out.",
        "Список чатов выезжает справа, если нажать сочетание клавиш или звёздочку в области уведомлений. Если звёздочки не видно, нажмите там стрелку ^ и вытащите её оттуда.");
    public static string QuickPanel => In("Quick panel:", "Быстрая панель:");
    public static string PressKeys => In("Press the keys…", "Нажмите клавиши…");
    public static string None => In("None", "Нет");
    public static string Space => In("Space", "Пробел");
    public static string ResetTo(string shortcut) => In($"Reset to {shortcut}", $"Вернуть {shortcut}");
    public static string RecordingHint => In("Esc cancels, Backspace removes the shortcut.", "Esc — отмена, Backspace — убрать сочетание.");
    public static string UnsafeShortcut => In("Use at least two of Ctrl, Alt, Shift and Win, or a key from F1 to F24.", "Нужны хотя бы две клавиши из Ctrl, Alt, Shift и Win или одна из F1–F24.");
    public static string TakenShortcut(string shortcut) => In(
        $"Windows or another program already uses {shortcut}. Choose another shortcut.", $"{shortcut} уже занято Windows или другой программой. Выберите другое сочетание.");
    public static string OpenAtLogin => In("Open at login", "Запускать при входе в систему");
    public static string ShowCloud => In("Show cloud chats", "Показывать облачные чаты");
    public static string AboutCloud => In(
        "When on, Claude Code asks claude.ai for the list once a minute, using your login. This app does not see the login.",
        "Когда включено, Claude Code раз в минуту запрашивает список у claude.ai под вашим входом. Само приложение данных входа не видит.");
    public static string CanClose => In("You can close this window: the app keeps running in the background.", "Окно можно закрыть: приложение продолжит работать в фоне.");

    /// <summary>Null when there is nothing to say.</summary>
    public static string? Of(CloudStatus cloud) => cloud.Phase switch
    {
        CloudPhase.Asking => In("Asking Claude Code for the list…", "Запрашиваю список у Claude Code…"),
        CloudPhase.Shown => In($"Cloud chats in the list: {cloud.Count}", $"Облачных чатов в списке: {cloud.Count}"),
        CloudPhase.Failed => cloud.Failure?.Problem switch
        {
            CloudProblem.NoClaude => In("Claude Code was not found on this computer.", "Claude Code на этом компьютере не найден."),
            CloudProblem.SignedOut => In("Claude Code is not signed in. Run “claude auth login” in Terminal.", "В Claude Code не выполнен вход. Выполните в Терминале «claude auth login»."),
            CloudProblem.Unsupported => In("This version of Claude Code cannot list cloud chats. Try updating it.", "Эта версия Claude Code не умеет выдавать список облачных чатов. Попробуйте её обновить."),
            CloudProblem.Refused => In($"Claude Code did not give the list: {cloud.Failure.Reason}", $"Claude Code не выдал список: {cloud.Failure.Reason}"),
            _ => In("The cloud chats could not be read. The next try is in a minute.", "Не удалось получить облачные чаты. Следующая попытка через минуту."),
        },
        _ => null,
    };

    /// <summary>Made-up chats for the pictures.</summary>
    public static List<Chat> Sample(DateTimeOffset now)
    {
        const string session = "local_00000000-0000-0000-0000-000000000000";
        Chat Make(string id, string title, ChatState state, double minutes, string? detail = null, int? step = null, int? total = null, bool cloud = false) => new()
        {
            Id = id, Title = title, State = state, Detail = detail, Step = step, Total = total, Since = now.AddMinutes(-minutes).AddSeconds(-10),
            AppSession = cloud ? null : session, CloudSession = cloud ? "session_00000000000000" : null,
        };
        return
        [
            Make("1", In("Export the report to Excel", "Экспорт отчёта в Excel"), ChatState.Waiting, 2, In("which date format?", "формат дат?")),
            Make("2", In("Sign in with an SMS code", "Вход по коду из SMS"), ChatState.Working, 12, In("Running the tests", "Запускаю тесты"), 3, 5),
            Make("3", In("Speed up client search", "Ускорить поиск клиентов"), ChatState.Working, 1, In("Reading the logs", "Читаю логи"), 1, 4, cloud: true),
            Make("4", In("Calendar bug", "Ошибка в календаре"), ChatState.Done, 8, In("Done, PR is open", "Готово, PR открыт")),
            Make("5", In("Landing page copy", "Тексты для лендинга"), ChatState.Free, 180),
            Make("6", In("Update dependencies", "Обновить зависимости"), ChatState.Free, 300),
        ];
    }
}
