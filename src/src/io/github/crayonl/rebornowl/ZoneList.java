package io.github.crayonl.rebornowl;

/**
 * 常用国家 / 地区的时区表（设置页下拉菜单用）。
 *
 * <p>每项为 {@code {显示名, IANA 时区 ID}}。下拉选中后直接写入
 * {@link Config#P_TIMEZONE}，选择后直接确认，并在设置框中显示名称。
 */
public final class ZoneList {

    /** Display name → time zone ID. */
    public static final String[][] ENTRIES = {
            // Asia
            {"China · Shanghai (Asia/Shanghai)", "Asia/Shanghai"},
            {"Hong Kong SAR (Asia/Hong_Kong)", "Asia/Hong_Kong"},
            {"Macau SAR (Asia/Macau)", "Asia/Macau"},
            {"Taiwan · Taipei (Asia/Taipei)", "Asia/Taipei"},
            {"Japan · Tokyo (Asia/Tokyo)", "Asia/Tokyo"},
            {"South Korea · Seoul (Asia/Seoul)", "Asia/Seoul"},
            {"Singapore (Asia/Singapore)", "Asia/Singapore"},
            {"Malaysia · Kuala Lumpur (Asia/Kuala_Lumpur)", "Asia/Kuala_Lumpur"},
            {"Thailand · Bangkok (Asia/Bangkok)", "Asia/Bangkok"},
            {"Vietnam · Ho Chi Minh City (Asia/Ho_Chi_Minh)", "Asia/Ho_Chi_Minh"},
            {"Indonesia · Jakarta (Asia/Jakarta)", "Asia/Jakarta"},
            {"Philippines · Manila (Asia/Manila)", "Asia/Manila"},
            {"India · New Delhi (Asia/Kolkata)", "Asia/Kolkata"},
            {"United Arab Emirates · Dubai (Asia/Dubai)", "Asia/Dubai"},
            {"Israel · Jerusalem (Asia/Jerusalem)", "Asia/Jerusalem"},
            {"Saudi Arabia · Riyadh (Asia/Riyadh)", "Asia/Riyadh"},
            {"Turkey · Istanbul (Europe/Istanbul)", "Europe/Istanbul"},
            // Europe
            {"United Kingdom · London (Europe/London)", "Europe/London"},
            {"Ireland · Dublin (Europe/Dublin)", "Europe/Dublin"},
            {"France · Paris (Europe/Paris)", "Europe/Paris"},
            {"Germany · Berlin (Europe/Berlin)", "Europe/Berlin"},
            {"Netherlands · Amsterdam (Europe/Amsterdam)", "Europe/Amsterdam"},
            {"Spain · Madrid (Europe/Madrid)", "Europe/Madrid"},
            {"Italy · Rome (Europe/Rome)", "Europe/Rome"},
            {"Switzerland · Zurich (Europe/Zurich)", "Europe/Zurich"},
            {"Sweden · Stockholm (Europe/Stockholm)", "Europe/Stockholm"},
            {"Norway · Oslo (Europe/Oslo)", "Europe/Oslo"},
            {"Poland · Warsaw (Europe/Warsaw)", "Europe/Warsaw"},
            {"Russia · Moscow (Europe/Moscow)", "Europe/Moscow"},
            {"Ukraine · Kyiv (Europe/Kyiv)", "Europe/Kyiv"},
            // Americas
            {"United States · New York (America/New_York)", "America/New_York"},
            {"United States · Chicago (America/Chicago)", "America/Chicago"},
            {"United States · Denver (America/Denver)", "America/Denver"},
            {"United States · Los Angeles (America/Los_Angeles)", "America/Los_Angeles"},
            {"United States · Alaska (America/Anchorage)", "America/Anchorage"},
            {"United States · Hawaii (Pacific/Honolulu)", "Pacific/Honolulu"},
            {"Canada · Toronto (America/Toronto)", "America/Toronto"},
            {"Canada · Vancouver (America/Vancouver)", "America/Vancouver"},
            {"Mexico · Mexico City (America/Mexico_City)", "America/Mexico_City"},
            {"Brazil · São Paulo (America/Sao_Paulo)", "America/Sao_Paulo"},
            {"Argentina · Buenos Aires (America/Argentina/Buenos_Aires)",
                    "America/Argentina/Buenos_Aires"},
            {"Chile · Santiago (America/Santiago)", "America/Santiago"},
            {"Peru · Lima (America/Lima)", "America/Lima"},
            // Oceania / Africa
            {"Australia · Sydney (Australia/Sydney)", "Australia/Sydney"},
            {"Australia · Perth (Australia/Perth)", "Australia/Perth"},
            {"New Zealand · Auckland (Pacific/Auckland)", "Pacific/Auckland"},
            {"Egypt · Cairo (Africa/Cairo)", "Africa/Cairo"},
            {"South Africa · Johannesburg (Africa/Johannesburg)", "Africa/Johannesburg"},
            {"Nigeria · Lagos (Africa/Lagos)", "Africa/Lagos"},
            {"Kenya · Nairobi (Africa/Nairobi)", "Africa/Nairobi"},
            {"Morocco · Casablanca (Africa/Casablanca)", "Africa/Casablanca"},
            // Generic
            {"UTC (Etc/UTC)", "Etc/UTC"},
    };

    public static final String[] LABELS;
    public static final String[] IDS;

    static {
        LABELS = new String[ENTRIES.length];
        IDS = new String[ENTRIES.length];
        for (int i = 0; i < ENTRIES.length; i++) {
            LABELS[i] = ENTRIES[i][0];
            IDS[i] = ENTRIES[i][1];
        }
    }

    private ZoneList() {}

    /** 找到 zoneId 对应的下拉下标；未找到返回 -1。 */
    public static int indexOf(String zoneId) {
        if (zoneId == null) {
            return -1;
        }
        String z = zoneId.trim();
        for (int i = 0; i < IDS.length; i++) {
            if (IDS[i].equalsIgnoreCase(z)) {
                return i;
            }
        }
        return -1;
    }

    /** 追加「自定义」项后的下标（用于「未匹配」时定位）。 */
    public static final int CUSTOM_INDEX = ENTRIES.length;
}
