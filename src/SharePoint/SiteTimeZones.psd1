# SharePoint regional-settings time zone ID -> Windows time zone ID.
#
# SharePoint reports a site's time zone only as its own integer ID, a
# description and the bias (RegionalSettings.TimeZone: Id, Description,
# Information); it has no Windows ID. Value conversion needs a TimeZoneInfo,
# which .NET finds by Windows ID on every platform (ICU maps it to IANA on
# Linux and macOS).
#
# Sources (2026-12-09): the SharePoint IDs and their zones from the
# PnP.Framework enum Enums/TimeZone.cs; the Windows IDs from Microsoft Learn
# "Default time zones". The pairing is hand-reviewed. Get-ImportSiteTimeZone
# also compares the zone's UTC offset with the bias SharePoint reports and
# stops on a mismatch, so a wrong entry cannot shift dates silently.
# IDs 0 (none), 1 and 52 (not used by SharePoint) have no entry.
#
# IanaAliases: .NET maps some Windows IDs to legacy IANA names (CLDR keeps
# them, e.g. Asia/Calcutta). Systems whose tzdata has no 'backward' links
# (some minimal Linux images, the Nix dev shell) lack those names, so the
# resolver falls back to the current canonical name.
@{
WindowsIds = @{
    2  = 'GMT Standard Time'                  # Dublin, Edinburgh, Lisbon, London
    3  = 'Romance Standard Time'              # Brussels, Copenhagen, Madrid, Paris
    4  = 'W. Europe Standard Time'            # Amsterdam, Berlin, Bern, Rome, Stockholm, Vienna
    5  = 'GTB Standard Time'                  # Athens, Bucharest
    6  = 'Central Europe Standard Time'       # Belgrade, Bratislava, Budapest, Ljubljana, Prague
    7  = 'E. Europe Standard Time'            # Minsk (UTC+02:00 in SharePoint's list)
    8  = 'E. South America Standard Time'     # Brasilia
    9  = 'Atlantic Standard Time'             # Atlantic Time (Canada)
    10 = 'Eastern Standard Time'              # Eastern Time (US and Canada)
    11 = 'Central Standard Time'              # Central Time (US and Canada)
    12 = 'Mountain Standard Time'             # Mountain Time (US and Canada)
    13 = 'Pacific Standard Time'              # Pacific Time (US and Canada)
    14 = 'Alaskan Standard Time'              # Alaska
    15 = 'Hawaiian Standard Time'             # Hawaii
    16 = 'UTC-11'                             # Midway Island, Samoa (UTC-11:00)
    17 = 'New Zealand Standard Time'          # Auckland, Wellington
    18 = 'E. Australia Standard Time'         # Brisbane
    19 = 'Cen. Australia Standard Time'       # Adelaide
    20 = 'Tokyo Standard Time'                # Osaka, Sapporo, Tokyo
    21 = 'Singapore Standard Time'            # Kuala Lumpur, Singapore
    22 = 'SE Asia Standard Time'              # Bangkok, Hanoi, Jakarta
    23 = 'India Standard Time'                # Chennai, Kolkata, Mumbai, New Delhi
    24 = 'Arabian Standard Time'              # Abu Dhabi, Muscat
    25 = 'Iran Standard Time'                 # Tehran
    26 = 'Arabic Standard Time'               # Baghdad
    27 = 'Israel Standard Time'               # Jerusalem
    28 = 'Newfoundland Standard Time'         # Newfoundland and Labrador
    29 = 'Azores Standard Time'               # Azores
    30 = 'UTC-02'                             # Mid-Atlantic (UTC-02:00)
    31 = 'Greenwich Standard Time'            # Monrovia, Reykjavik
    32 = 'SA Eastern Standard Time'           # Cayenne, Fortaleza
    33 = 'SA Western Standard Time'           # Georgetown, La Paz, San Juan
    34 = 'US Eastern Standard Time'           # Indiana (East)
    35 = 'SA Pacific Standard Time'           # Bogota, Lima, Quito
    36 = 'Canada Central Standard Time'       # Saskatchewan
    37 = 'Central Standard Time (Mexico)'     # Guadalajara, Mexico City, Monterrey
    38 = 'US Mountain Standard Time'          # Arizona
    39 = 'Dateline Standard Time'             # International Date Line West
    40 = 'Fiji Standard Time'                 # Fiji Islands, Marshall Islands
    41 = 'Central Pacific Standard Time'      # Magadan, Solomon Islands, New Caledonia
    42 = 'Tasmania Standard Time'             # Hobart
    43 = 'West Pacific Standard Time'         # Guam, Port Moresby
    44 = 'AUS Central Standard Time'          # Darwin
    45 = 'China Standard Time'                # Beijing, Chongqing, Hong Kong SAR, Urumqi
    46 = 'N. Central Asia Standard Time'      # Novosibirsk
    47 = 'West Asia Standard Time'            # Tashkent
    48 = 'Afghanistan Standard Time'          # Kabul
    49 = 'Egypt Standard Time'                # Cairo
    50 = 'South Africa Standard Time'         # Harare, Pretoria
    51 = 'Russian Standard Time'              # Moscow, St. Petersburg, Volgograd
    53 = 'Cape Verde Standard Time'           # Cape Verde Islands
    54 = 'Azerbaijan Standard Time'           # Baku
    55 = 'Central America Standard Time'      # Central America
    56 = 'E. Africa Standard Time'            # Nairobi
    57 = 'Central European Standard Time'     # Sarajevo, Skopje, Warsaw, Zagreb
    58 = 'Ekaterinburg Standard Time'         # Ekaterinburg
    59 = 'FLE Standard Time'                  # Helsinki, Kyiv, Riga, Sofia, Tallinn, Vilnius
    60 = 'Greenland Standard Time'            # Greenland
    61 = 'Myanmar Standard Time'              # Yangon (Rangoon)
    62 = 'Nepal Standard Time'                # Kathmandu
    63 = 'North Asia East Standard Time'      # Irkutsk
    64 = 'North Asia Standard Time'           # Krasnoyarsk
    65 = 'Pacific SA Standard Time'           # Santiago
    66 = 'Sri Lanka Standard Time'            # Sri Jayawardenepura
    67 = 'Tonga Standard Time'                # Nuku'alofa
    68 = 'Vladivostok Standard Time'          # Vladivostok
    69 = 'W. Central Africa Standard Time'    # West Central Africa
    70 = 'Yakutsk Standard Time'              # Yakutsk
    71 = 'Central Asia Standard Time'         # Astana, Dhaka
    72 = 'Korea Standard Time'                # Seoul
    73 = 'W. Australia Standard Time'         # Perth
    74 = 'Arab Standard Time'                 # Kuwait, Riyadh
    75 = 'Taipei Standard Time'               # Taipei
    76 = 'AUS Eastern Standard Time'          # Canberra, Melbourne, Sydney
    77 = 'Mountain Standard Time (Mexico)'    # Chihuahua, La Paz, Mazatlan
    78 = 'Pacific Standard Time (Mexico)'     # Tijuana, Baja California
    79 = 'Jordan Standard Time'               # Amman
    80 = 'Middle East Standard Time'          # Beirut
    81 = 'Central Brazilian Standard Time'    # Manaus
    82 = 'Georgian Standard Time'             # Tbilisi
    83 = 'Namibia Standard Time'              # Windhoek
    84 = 'Caucasus Standard Time'             # Yerevan
    85 = 'Argentina Standard Time'            # Buenos Aires
    86 = 'Morocco Standard Time'              # Casablanca
    87 = 'Pakistan Standard Time'             # Islamabad, Karachi
    88 = 'Venezuela Standard Time'            # Caracas
    89 = 'Mauritius Standard Time'            # Port Louis
    90 = 'Montevideo Standard Time'           # Montevideo
    91 = 'Paraguay Standard Time'             # Asuncion
    92 = 'Russia Time Zone 11'                # Petropavlovsk-Kamchatsky
    93 = 'UTC'                                # Coordinated Universal Time
    94 = 'Ulaanbaatar Standard Time'          # Ulaanbaatar
}

IanaAliases = @{
    'Asia/Calcutta'         = 'Asia/Kolkata'
    'America/Indianapolis'  = 'America/Indiana/Indianapolis'
    'Europe/Kiev'           = 'Europe/Kyiv'
    'America/Godthab'       = 'America/Nuuk'
    'Asia/Rangoon'          = 'Asia/Yangon'
    'Asia/Katmandu'         = 'Asia/Kathmandu'
    'America/Buenos_Aires'  = 'America/Argentina/Buenos_Aires'
    'Asia/Saigon'           = 'Asia/Ho_Chi_Minh'
    'Pacific/Truk'          = 'Pacific/Chuuk'
    'Pacific/Ponape'        = 'Pacific/Pohnpei'
    'Atlantic/Faeroe'       = 'Atlantic/Faroe'
}
}
