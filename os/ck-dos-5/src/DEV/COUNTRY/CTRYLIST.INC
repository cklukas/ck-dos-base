;
;	Countries of COUNTRY.SYS, read twice by mkcntry.asm
;
;	The first code page of a country is its default.  Where MS-DOS 5.00
;	and 6.22 differ, the values are those of 6.22.
;
;	country, code page, collating table, case table, DBCS table,
;	date format, currency symbol, thousands separator, decimal separator,
;	date separator, time separator, currency format, currency digits,
;	hours, list separator
;
	ctry	001,437,col_437,uc_437,dbcs_no,DATE_MDY,<'$'>,',','.','/',':',0,2,HR12,','	; United States
	ctry	001,850,col_850,uc_850,dbcs_no,DATE_MDY,<'$'>,',','.','/',':',0,2,HR12,','
	ctry	002,850,col_850,uc_850,dbcs_no,DATE_YMD,<'$'>,' ',',','-',':',3,2,HR24,';'	; Canada (French)
	ctry	002,863,col_863,uc_863,dbcs_no,DATE_YMD,<'$'>,' ',',','-',':',3,2,HR24,';'
	ctry	003,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR12,','	; Latin America
	ctry	003,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR12,','
	ctry	004,850,col_850,uc_850,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR24,','	; Canada (English)
	ctry	004,863,col_863,uc_863,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR24,','
	ctry	007,866,col_866,uc_866,dbcs_no,DATE_DMY,<224,'.'>,' ','.','.',':',3,2,HR24,';'	; Russia
	ctry	007,437,col_437,uc_437,dbcs_no,DATE_DMY,<'r.'>,' ','.','.',':',3,2,HR24,';'
	ctry	007,850,col_850,uc_850,dbcs_no,DATE_DMY,<'r.'>,' ','.','.',':',3,2,HR24,';'
	ctry	007,852,col_852,uc_852,dbcs_no,DATE_DMY,<'r.'>,' ','.','.',':',3,2,HR24,';'
	ctry	007,855,col_855,uc_855,dbcs_no,DATE_DMY,<225,'.'>,' ','.','.',':',3,2,HR24,';'
	ctry	027,437,col_437,uc_437,dbcs_no,DATE_YMD,<'R'>,' ',',','-',':',0,2,HR24,','	; South Africa
	ctry	027,850,col_850,uc_850,dbcs_no,DATE_YMD,<'R'>,' ',',','-',':',0,2,HR24,','
	ctry	030,869,col_869,uc_869,dbcs_no,DATE_DMY,<167,235,244>,'.',',','/',':',1,2,HR12,','	; Greece
	ctry	030,850,col_ea850,uc_ea850,dbcs_no,DATE_DMY,<'Drs'>,'.',',','/',':',1,2,HR12,','
	ctry	031,850,col_nl850,uc_nl850,dbcs_no,DATE_DMY,<159>,'.',',','-',':',2,2,HR24,';'	; Netherlands
	ctry	031,437,col_nl437,uc_nl437,dbcs_no,DATE_DMY,<159>,'.',',','-',':',2,2,HR24,';'
	ctry	032,850,col_be850,uc_sp850,dbcs_no,DATE_DMY,<'BF'>,'.',',','/',':',3,2,HR24,';'	; Belgium
	ctry	032,437,col_be437,uc_be437,dbcs_no,DATE_DMY,<'BF'>,'.',',','/',':',3,2,HR24,';'
	ctry	033,850,col_850,uc_850,dbcs_no,DATE_DMY,<'F'>,' ',',','/',':',3,2,HR24,';'	; France
	ctry	033,437,col_437,uc_437,dbcs_no,DATE_DMY,<'F'>,' ',',','/',':',3,2,HR24,';'
	ctry	034,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'Pts'>,'.',',','/',':',3,0,HR24,';'	; Spain
	ctry	034,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<158>,'.',',','/',':',3,0,HR24,';'
	ctry	035,855,col_855,uc_855,dbcs_no,DATE_DMY,<208,235,'.'>,' ',',','.','.',3,2,HR24,';'	; Bulgaria
	ctry	035,850,col_ea850,uc_ea850,dbcs_no,DATE_DMY,<'Lv'>,' ',',','.','.',0,2,HR24,';'
	ctry	036,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Ft'>,' ',',','.','.',0,2,HR24,';'	; Hungary
	ctry	036,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Ft'>,' ',',','.','.',0,2,HR24,';'
	ctry	038,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','	; Yugoslavia
	ctry	038,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','
	ctry	038,855,col_855,uc_855,dbcs_no,DATE_YMD,<167,183,212>,'.',',','-',':',2,2,HR24,','
	ctry	039,850,col_850,uc_850,dbcs_no,DATE_DMY,<'L.'>,'.',',','/','.',2,0,HR24,';'	; Italy
	ctry	039,437,col_437,uc_437,dbcs_no,DATE_DMY,<'L.'>,'.',',','/','.',2,0,HR24,';'
	ctry	040,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Lei'>,'.',',','-',':',2,2,HR24,','	; Romania
	ctry	040,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Lei'>,'.',',','-',':',2,2,HR24,','
	ctry	041,850,col_sw850,uc_sp850,dbcs_no,DATE_DMY,<'SFr.'>,"'",'.','.',':',2,2,HR24,';'	; Switzerland
	ctry	041,437,col_sw437,uc_be437,dbcs_no,DATE_DMY,<'SFr.'>,"'",'.','.',':',2,2,HR24,';'
	ctry	042,852,col_852,uc_852,dbcs_no,DATE_DMY,<'K',159>,' ',',','.','.',3,2,HR24,','	; Czech Republic
	ctry	042,850,col_ea850,uc_ea850,dbcs_no,DATE_DMY,<'Kc'>,' ',',','.','.',3,2,HR24,','
	ctry	043,850,col_850,uc_gr850,dbcs_no,DATE_DMY,<'S'>,'.',',','.',':',2,2,HR24,';'	; Austria
	ctry	043,437,col_437,uc_437,dbcs_no,DATE_DMY,<'S'>,'.',',','.',':',2,2,HR24,';'
	ctry	044,850,col_850,uc_850,dbcs_no,DATE_DMY,<156>,',','.','/',':',0,2,HR24,','	; United Kingdom
	ctry	044,437,col_437,uc_437,dbcs_no,DATE_DMY,<156>,',','.','/',':',0,2,HR24,','
	ctry	045,850,col_dk850,uc_sp850,dbcs_no,DATE_DMY,<'kr'>,'.',',','-','.',2,2,HR24,';'	; Denmark
	ctry	045,865,col_dk865,uc_865,dbcs_no,DATE_DMY,<'kr'>,'.',',','-','.',2,2,HR24,';'
	ctry	046,850,col_sv850,uc_sp850,dbcs_no,DATE_YMD,<'kr'>,' ',',','-','.',3,2,HR24,';'	; Sweden
	ctry	046,437,col_sv437,uc_be437,dbcs_no,DATE_YMD,<'kr'>,' ',',','-','.',3,2,HR24,';'
	ctry	047,850,col_no850,uc_sp850,dbcs_no,DATE_DMY,<'kr'>,' ',',','.',':',2,2,HR24,';'	; Norway
	ctry	047,865,col_no865,uc_865,dbcs_no,DATE_DMY,<'kr'>,' ',',','.',':',2,2,HR24,';'
	ctry	048,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Z',136>,' ',',','.',':',0,2,HR24,';'	; Poland
	ctry	048,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Zl'>,' ',',','.',':',0,2,HR24,';'
	ctry	049,850,col_850,uc_gr850,dbcs_no,DATE_DMY,<'DM'>,'.',',','.',':',3,2,HR24,';'	; Germany
	ctry	049,437,col_437,uc_437,dbcs_no,DATE_DMY,<'DM'>,'.',',','.',':',3,2,HR24,';'
	ctry	052,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'N$'>,',','.','/',':',0,2,HR12,','	; Mexico
	ctry	052,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'N$'>,',','.','/',':',0,2,HR12,','
	ctry	054,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'$'>,'.',',','/','.',0,2,HR24,','	; Argentina
	ctry	054,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'$'>,'.',',','/','.',0,2,HR24,','
	ctry	055,850,col_850,uc_ea850,dbcs_no,DATE_DMY,<'Cr$'>,'.',',','/',':',2,2,HR24,';'	; Brazil
	ctry	055,437,col_437,uc_437,dbcs_no,DATE_DMY,<'Cr$'>,'.',',','/',':',2,2,HR24,';'
	ctry	056,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'$'>,'.',',','/',':',0,2,HR24,','	; Chile
	ctry	056,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'$'>,'.',',','/',':',0,2,HR24,','
	ctry	057,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'$'>,'.',',','/',':',0,2,HR12,','	; Colombia
	ctry	057,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'$'>,'.',',','/',':',0,2,HR12,','
	ctry	058,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'Bs.'>,'.',',','/',':',0,2,HR12,','	; Venezuela
	ctry	058,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'Bs.'>,'.',',','/',':',0,2,HR12,','
	ctry	060,437,col_437,uc_437,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR12,','	; Malaysia
	ctry	061,437,col_437,uc_437,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR24,','	; International English
	ctry	061,850,col_850,uc_850,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR24,','
	ctry	064,437,col_437,uc_437,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR24,','	; New Zealand
	ctry	064,850,col_850,uc_850,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR24,','
	ctry	065,437,col_437,uc_437,dbcs_no,DATE_DMY,<'$'>,',','.','/',':',0,2,HR12,','	; Singapore
	ctry	081,437,col_437,uc_437,dbcs_no,DATE_YMD,<157>,',','.','/',':',0,0,HR12,','	; Japan
	ctry	081,932,col_932,uc_932,dbcs_932,DATE_YMD,<'\'>,',','.','/',':',0,0,HR12,','
	ctry	082,437,col_437,uc_437,dbcs_no,DATE_YMD,<'W'>,',','.','-',':',0,2,HR24,','	; Korea
	ctry	082,934,col_934,uc_932,dbcs_934,DATE_YMD,<'\'>,',','.','-',':',0,0,HR24,','
	ctry	086,437,col_437,uc_437,dbcs_no,DATE_YMD,<157>,',','.','.',':',0,2,HR12,','	; PRC
	ctry	086,936,col_936,uc_932,dbcs_936,DATE_YMD,<'\'>,',','.','.',':',0,2,HR12,','
	ctry	088,437,col_437,uc_437,dbcs_no,DATE_YMD,<'NT$'>,',','.','/',':',0,2,HR12,','	; Taiwan
	ctry	088,938,col_936,uc_932,dbcs_938,DATE_YMD,<'$'>,',','.','/',':',0,2,HR12,','
	ctry	090,857,col_857,uc_857,dbcs_no,DATE_DMY,<'TL'>,'.',',','/',':',0,2,HR24,';'	; Turkey
	ctry	090,850,col_tr850,uc_tr850,dbcs_no,DATE_DMY,<'TL'>,'.',',','/',':',0,2,HR24,';'
	ctry	091,437,col_437,uc_437,dbcs_no,DATE_DMY,<'Rs'>,'.',',','/',':',0,2,HR24,','	; India
	ctry	351,850,col_850,uc_850,dbcs_no,DATE_DMY,<'Esc.'>,'.',',','-',':',3,2,HR24,';'	; Portugal
	ctry	351,860,col_860,uc_860,dbcs_no,DATE_DMY,<'Esc.'>,'.',',','-',':',3,2,HR24,';'
	ctry	353,850,col_850,uc_850,dbcs_no,DATE_DMY,<'IR',156>,',','.','/',':',0,2,HR24,','	; Ireland
	ctry	353,437,col_437,uc_437,dbcs_no,DATE_DMY,<'IR',156>,',','.','/',':',0,2,HR24,','
	ctry	354,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'kr'>,' ',',','-',':',3,2,HR24,';'	; Iceland
	ctry	354,861,col_861,uc_861,dbcs_no,DATE_YMD,<165,'Kr'>,' ',',','-',':',3,2,HR24,';'
	ctry	355,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Lek'>,'.',',','-',':',0,2,HR24,','	; Albania
	ctry	355,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Lek'>,'.',',','-',':',0,2,HR24,','
	ctry	358,850,col_fi850,uc_sp850,dbcs_no,DATE_DMY,<'mk'>,' ',',','.','.',3,2,HR24,';'	; Finland
	ctry	358,437,col_sv437,uc_be437,dbcs_no,DATE_DMY,<'mk'>,' ',',','.','.',3,2,HR24,';'
	ctry	359,855,col_855,uc_855,dbcs_no,DATE_DMY,<208,235,'.'>,' ',',','.','.',3,2,HR24,';'	; Bulgaria
	ctry	359,850,col_ea850,uc_ea850,dbcs_no,DATE_DMY,<'Lv'>,' ',',','.','.',0,2,HR24,';'
	ctry	381,855,col_855,uc_855,dbcs_no,DATE_YMD,<167,183,212>,'.',',','-',':',2,2,HR24,','	; Serbia
	ctry	381,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','
	ctry	384,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','	; Croatia
	ctry	384,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','
	ctry	386,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','	; Slovenia
	ctry	386,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','
	ctry	387,852,col_852,uc_852,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','	; Bosnia
	ctry	387,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','
	ctry	389,855,col_855,uc_855,dbcs_no,DATE_YMD,<167,168,212>,'.',',','-',':',2,2,HR24,','	; Macedonia
	ctry	389,850,col_ea850,uc_ea850,dbcs_no,DATE_YMD,<'Din'>,'.',',','-',':',2,2,HR24,','
	ctry	421,852,col_852,uc_852,dbcs_no,DATE_DMY,<'Sk'>,' ',',','.','.',3,2,HR24,';'	; Slovakia
	ctry	421,850,col_ea850,uc_ea850,dbcs_no,DATE_DMY,<'Sk'>,' ',',','.','.',3,2,HR24,';'
	ctry	593,850,col_sp850,uc_sp850,dbcs_no,DATE_DMY,<'$'>,'.',',','/',':',0,2,HR24,','	; Ecuador
	ctry	593,437,col_sp437,uc_437,dbcs_no,DATE_DMY,<'$'>,'.',',','/',':',0,2,HR24,','
	ctry	711,437,col_437,uc_437,dbcs_no,DATE_YMD,<'EA$'>,'.',',','-',':',0,2,HR24,','	; (currency EA$)
	ctry	785,850,col_850,uc_850,dbcs_no,DATE_DMY,<207>,'.',',','/',':',3,3,HR12,';'	; Arab States
	ctry	785,864,col_864,uc_437,dbcs_no,DATE_DMY,<164>,'.',',','/',':',3,3,HR12,';'
	ctry	852,437,col_437,uc_437,dbcs_no,DATE_DMY,<'HK$'>,',','.','/',':',0,2,HR24,','	; Hong Kong
	ctry	886,437,col_437,uc_437,dbcs_no,DATE_YMD,<'NT$'>,',','.','/',':',0,2,HR12,','	; Taiwan
	ctry	886,938,col_936,uc_932,dbcs_938,DATE_YMD,<'$'>,',','.','/',':',0,2,HR12,','
	ctry	972,850,col_850,uc_850,dbcs_no,DATE_DMY,<'NIS'>,',','.','/',':',0,2,HR24,','	; Israel
	ctry	972,862,col_862,uc_862,dbcs_no,DATE_DMY,<153>,',','.','/',':',2,2,HR24,','
