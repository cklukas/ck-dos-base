/* MEM as MS-DOS 6.22 has it, for a DOS version of 6.20 or above: its
   switches, its paging and its reports.  The memory itself is read with the
   functions of MEM.C.  As in 6.22 a size includes the arena header.        */

#include "stdio.h"
#include "dos.h"
#include "string.h"
#include "stdlib.h"
#include "mem.h"

int      printf();
int      sprintf();

#define EMS             0x67
#define RESERVED        393216l         /* 640 KB to 1 MB */
#define SCREENROWS      (*(unsigned char far *) 0x00400084l)    /* less one; 0 with a CGA */

/* One block of memory on its way to a report.                              */
struct BLOCK {
        unsigned Seg;
        unsigned long Bytes;
        int      Region;                /* 0 below 640 KB, or that of the UMB */
        unsigned Owner;                 /* PSP; 0 for the system and free memory */
        char     *Name;                 /* NULL for none */
        char     *Type;
        char     Part;                  /* the signature of a part of a system
                                           data block, NUL for a block */
        };
#define BIOSSEG         0x70
#define FREE(Block)     ((Block) -> Type[0] == '-')
#define DRIVER(Block)   ((Block) -> Part == 'D' || (Block) -> Part == 'I')

static char     Report = NUL;           /* C, D, F or M */
static char     Page = FALSE;
static char     All = FALSE;
static char     Module[128];
static int      Rows = 0;               /* lines since the last page */
static char     Text[160];              /* the line under construction */
static struct COUNTRYINFO {              /* INT 21h AH=38h */
        unsigned Date;
        char     Currency[5];
        char     Thousands[2];
        char     Rest[25];
        } Country;

/*---------------------------------------------------------------------------*/
/* Lines are put together from columns: right-aligned with a positive width,
   left-aligned with a negative one.                                        */
static void Put(Field,Width)
char *Field;
int Width;
{
        int Pad = (Width < 0 ? -Width : Width) - (int) strlen(Field);
        char *End = Text + strlen(Text);

        if (Width > 0) for (; Pad > 0; Pad--) *End++ = BLANK;
        strcpy(End,Field);
        End += strlen(End);
        if (Width < 0) for (; Pad > 0; Pad--) *End++ = BLANK;
        *End = NUL;
}

static void Line(Last)
char *Last;
{
        union REGS Key;

        printf("%s%s\n",Text,Last);
        Text[0] = NUL;
        if (++Rows < (SCREENROWS != 0 ? (int) SCREENROWS : 24) || !Page) return;
        Rows = 0;
        printf("Press any key to continue . . .");
        Key.x.ax = 0x0C08;              /* a new key; Ctrl-C ends MEM */
        intdos(&Key,&Key);
        Key.x.dx = Key.x.ax;
        Key.x.ax = 0x0800;              /* the rest of a function key */
        if (Key.h.dl == 0) intdos(&Key,&Key);
        printf("\n");
}

static char *Number(Value)
unsigned long Value;
{
        static char Digits[16];
        char *To = Digits + sizeof(Digits) - 1;
        int  Count = 0;

        *To = NUL;
        do      {
                if (Count == 3)
                        {
                        *--To = Country.Thousands[0];
                        Count = 0;
                        }
                *--To = (char) ('0' + (int) (Value % 10l));
                Value /= 10l;
                Count++;
                } while (Value != 0l);
        return To;
}

static char *Kilobytes(Bytes)
unsigned long Bytes;
{
        return Number((Bytes + 512l) / 1024l);
}

/* "2,656" and "(3K)", in columns of these widths */
static void PutSize(Bytes,Width,KWidth)
unsigned long Bytes;
int Width;
int KWidth;
{
        char K[16];

        Put(Number(Bytes),Width);
        sprintf(K,"(%sK)",Kilobytes(Bytes));
        Put(K,KWidth);
}

static void PutSegment(Seg)
unsigned Seg;
{
        char Hex[12];

        sprintf(Hex,"   %05X",Seg);
        Put(Hex,0);
}

/*---------------------------------------------------------------------------*/
/* The file name that CONFIG.SYS gave a part of the system data.            */
static char *ConfigName(Config)
struct ARENA far *Config;
{
        static char Name[9];
        int  i;

        for (i = 0; i < 8 && Config -> OwnerName[i] != BLANK; i++)
                Name[i] = Config -> OwnerName[i];
        Name[i] = NUL;
        return Name;
}

/* "FILES=30": a part of the system data with its value, read from the table
   itself.  SFT blocks have the number of their entries at 4; the first five
   files are in DOS.  The interrupt stacks have number and size at 2 and 6. */
static char *ConfigType(Config)
struct ARENA far *Config;
{
        static char Type[32];
        unsigned far *Table;

        FP_SEG(Table) = FP_SEG(Config) + 1;
        FP_OFF(Table) = 0;
        switch (Config -> Signature)
                {
                case 'D':
                case 'I':
                        sprintf(Type,"Installed Device=%s",ConfigName(Config));
                        break;
                case 'F': sprintf(Type,"FILES=%u",Table[2] + 5); break;
                case 'X': sprintf(Type,"FCBS=%u",Table[2]); break;
                case 'B': sprintf(Type,"BUFFERS=%u",SysVarsPtr -> BufferValues); break;
                case 'L': sprintf(Type,"LASTDRIVE=%c",'A' + SysVarsPtr -> CdsCount - 1); break;
                case 'S': sprintf(Type,"STACKS=%u,%u",Table[1],Table[3]); break;
                case 'T': strcpy(Type,"INSTALL="); break;
                case 'K': strcpy(Type,"MSDOS System Program"); break;
                default:  Type[0] = NUL; break;
                }
        return Type;
}

/*---------------------------------------------------------------------------*/
/* Give Visit each block of memory in the order of the addresses, and each
   part of a system data block after it.  The arenas that bridge what is
   not memory end a region of upper memory and are no blocks.               */
static void Walk(Visit)
void (*Visit)(struct BLOCK *);
{
        struct BLOCK Block;
        struct ARENA far *Arena;
        struct ARENA far *Config;
        unsigned KernelSeg = FP_SEG(SysVarsPtr);
        unsigned End;

        memset(&Block,0,sizeof(Block));
        Block.Bytes = 0x400l;
        Block.Type = "Interrupt Vector";
        (*Visit)(&Block);
        Block.Seg = 0x40;
        Block.Bytes = 0x100l;
        Block.Type = "ROM Communication Area";
        (*Visit)(&Block);
        Block.Seg = 0x50;
        Block.Bytes = 0x200l;
        Block.Type = "DOS Communication Area";
        (*Visit)(&Block);

        FP_SEG(Arena) = *ArenaHeadPtr;
        FP_OFF(Arena) = 0;
        FP_OFF(Config) = 0;

        /* DOS is above the BIOS unless it is in the HMA or in a system data block. */
        if (KernelSeg > FP_SEG(Arena)) KernelSeg = FP_SEG(Arena);
        Block.Seg = BIOSSEG;
        Block.Bytes = (unsigned long) (KernelSeg - BIOSSEG) * 16l;
        Block.Name = "IO";
        Block.Type = "System Data";
        BlockDeviceNumber = 0;
        (*Visit)(&Block);
        if (KernelSeg < FP_SEG(Arena))
                {
                Block.Seg = KernelSeg;
                Block.Bytes = (unsigned long) (FP_SEG(Arena) - KernelSeg) * 16l;
                Block.Name = "MSDOS";
                (*Visit)(&Block);
                }

        for (;;)
                {
                End = FP_SEG(Arena) + Arena -> Paragraphs + 1;
                Block.Seg = FP_SEG(Arena);
                Block.Bytes = (unsigned long) (Arena -> Paragraphs + 1) * 16l;
                Block.Owner = Arena -> Owner == 8 ? 0 : Arena -> Owner;
                if (Arena -> Owner == 8 && IsSystemCode(Arena))
                        {
                        if (End > ConvTop || End < Block.Seg)
                                Block.Region++;
                        else    {
                                Block.Name = "MSDOS";
                                Block.Type = "System Program";
                                (*Visit)(&Block);
                                }
                        }
                else if (Arena -> Owner == 8)
                        {
                        Block.Name = "IO";
                        Block.Type = "System Data";
                        (*Visit)(&Block);
                        for (FP_SEG(Config) = Block.Seg + 1; FP_SEG(Config) < End;
                             FP_SEG(Config) += Config -> Paragraphs + 1)
                                {
                                Block.Part = Config -> Signature;
                                Block.Seg = FP_SEG(Config);
                                Block.Bytes = (unsigned long) (Config -> Paragraphs + 1) * 16l;
                                Block.Name = DRIVER(&Block) ? ConfigName(Config) : "MSDOS";
                                Block.Type = ConfigType(Config);
                                (*Visit)(&Block);
                                }
                        Block.Part = NUL;
                        }
                else    {
                        Block.Name = OwnerOf(Arena);
                        Block.Type = TypeOf(Arena);
                        (*Visit)(&Block);
                        }
                if (Arena -> Signature == 'Z') break;
                FP_SEG(Arena) = End;
                }
}

/*---------------------------------------------------------------------------*/
/* MEM /DEBUG                                                               */
static int      DetailRegion;

/* "XMSXXXX0  Installed Device=": the devices in Seg to End paragraphs, on
   lines of their own but for the first if there is a line already.         */
static void DeviceLines(Seg,End,Type)
unsigned Seg;
unsigned End;
char *Type;
{
        struct DEVICEHEADER far *Device;
        unsigned At;

        for (Device = SysVarsPtr -> DeviceDriverChain; FP_OFF(Device) != 0xFFFF;
             Device = Device -> NextDeviceHeader)
                {
                At = FP_SEG(Device) + (FP_OFF(Device) >> 4);
                if (At < Seg || At >= End) continue;
                if (Text[0] == NUL) Put("",35);
                Put("     ",0);
                Put(DeviceName(Device),-8);
                Put("  ",0);
                Line(Type);
                }
}

static void Detail(Block)
struct BLOCK *Block;
{
        if (Block -> Region != DetailRegion)
                {
                Line("");
                if (DetailRegion == 0)
                        {
                        Line("Upper Memory Detail:");
                        Line("");
                        Line("  Segment  Region       Total        Name         Type");
                        Line("  -------  ------  ----------------  -----------  --------");
                        }
                DetailRegion = Block -> Region;
                }
        if (Block -> Part == NUL) PutSegment(Block -> Seg);
        else    Put("",8);
        if (Block -> Part == NUL && Block -> Region != 0)
                Put(Number((unsigned long) Block -> Region),8);
        else    Put("",8);
        PutSize(Block -> Bytes,11,8);
        if (DRIVER(Block))
                DeviceLines(Block -> Seg + 1,Block -> Seg + (unsigned) (Block -> Bytes >> 4),Block -> Type);
        if (Block -> Part == NUL || Text[0] != NUL)
                {
                Put("  ",0);
                if (Block -> Part == NUL && Block -> Name != 0) Put(Block -> Name,-11);
                else    Put("",11);
                Put("  ",0);
                Line(Block -> Type);
                }
        if (Block -> Seg == BIOSSEG)
                DeviceLines(Block -> Seg,*ArenaHeadPtr,"System Device Driver");
}

/*---------------------------------------------------------------------------*/
/* MEM /MODULE name                                                         */
static unsigned long ModuleBytes;

/* DOS's own part of a system data block, which is counted for MSDOS and not
   for IO                                                                   */
static unsigned long KernelBytes(Block)
struct BLOCK *Block;
{
        struct ARENA far *Config;
        unsigned End = Block -> Seg + (unsigned) (Block -> Bytes >> 4);

        if (Block -> Part != NUL || Block -> Seg == BIOSSEG ||
            strcmp(Block -> Name,"IO") != 0) return 0l;
        FP_OFF(Config) = 0;
        for (FP_SEG(Config) = Block -> Seg + 1; FP_SEG(Config) < End;
             FP_SEG(Config) += Config -> Paragraphs + 1)
                if (Config -> Signature == 'K')
                        return (unsigned long) (Config -> Paragraphs + 1) * 16l;
        return 0l;
}

static void ModulePart(Block)
struct BLOCK *Block;
{
        char Name[9];
        int  i;
        unsigned long Bytes;

        if (Block -> Name == 0 ||
            (Block -> Part != NUL && Block -> Part != 'K' && !DRIVER(Block))) return;
        for (i = 0; i < 8 && Block -> Name[i] != NUL && Block -> Name[i] != BLANK; i++)
                Name[i] = Block -> Name[i];
        Name[i] = NUL;
        if (strcmp(Name,Module) != 0) return;
        if (ModuleBytes == 0l)
                {
                Line("");
                Put(Module,0);
                Line(" is using the following memory:");
                Line("");
                Line("  Segment  Region       Total        Type");
                Line("  -------  ------  ----------------  --------");
                }
        Bytes = Block -> Bytes - KernelBytes(Block);
        PutSegment(Block -> Seg);
        Put(Block -> Region != 0 ? Number((unsigned long) Block -> Region) : "",8);
        PutSize(Bytes,11,8);
        Put("  ",0);
        Line(Block -> Type);
        ModuleBytes += Bytes;
}

static void DisplayModule()
{
        Walk(ModulePart);
        if (ModuleBytes == 0l)
                {
                Put(Module,0);
                Line(" is not currently in memory.");
                return;
                }
        Line("                   ----------------");
        Put("  Total Size:",0);
        PutSize(ModuleBytes,14,8);
        Line("");
}

/*---------------------------------------------------------------------------*/
/* MEM /FREE: the free blocks below 640 KB, then a line for each region of
   upper memory.  MEM's own blocks are free, as they are when it has ended. */
static unsigned long LowFree;
static int      FreeRegion;             /* the region these add up */
static unsigned long RegionBytes, RegionFree, RegionLargest;

static void LowFreeTotal()
{
        Line("");
        Put("  Total Free:",0);
        PutSize(LowFree,8,8);
        Line("");
        Line("");
}

static void RegionLine()
{
        if (RegionBytes == 0l) return;
        Put(Number((unsigned long) FreeRegion),7);
        PutSize(RegionLargest,10,7);
        PutSize(RegionFree,9,7);
        PutSize(RegionBytes,9,7);
        Line("");
        RegionBytes = RegionFree = RegionLargest = 0l;
}

static void FreePart(Block)
struct BLOCK *Block;
{
        char IsFree = FREE(Block) || Block -> Owner == MemPsp;

        if (Block -> Part != NUL) return;
        if (Block -> Region == 0)
                {
                if (!IsFree) return;
                PutSegment(Block -> Seg);
                PutSize(Block -> Bytes,13,8);
                Line("");
                LowFree += Block -> Bytes;
                return;
                }
        if (FreeRegion == 0)
                {
                LowFreeTotal();
                Line("Free Upper Memory:");
                Line("");
                Line("  Region   Largest Free     Total Free      Total Size");
                Line("  ------  --------------  --------------  --------------");
                }
        if (Block -> Region != FreeRegion) RegionLine();
        FreeRegion = Block -> Region;
        RegionBytes += Block -> Bytes;
        if (!IsFree) return;
        RegionFree += Block -> Bytes;
        if (Block -> Bytes > RegionLargest) RegionLargest = Block -> Bytes;
}

static void DisplayFree()
{
        Line("");
        Line("Free Conventional Memory:");
        Line("");
        Line("  Segment         Total");
        Line("  -------   -----------------");
        Walk(FreePart);
        RegionLine();
        if (FreeRegion != 0) return;
        LowFreeTotal();
        Line("No upper memory available");
}

/*---------------------------------------------------------------------------*/
/* The sums of the other reports, and the rows of MEM /CLASSIFY.  MEM's
   program is free, as it is when MEM has ended.                            */
static unsigned long UpperBytes;

static void ClassPart(Block)
struct BLOCK *Block;
{
        int Column = Block -> Region != 0 ? UPPER : CONV;

        if (Block -> Part == NUL && Column == UPPER) UpperBytes += Block -> Bytes;
        if (Block -> Part != NUL)
                {
                if (!DRIVER(Block)) return;
                AddClass(Column,0,Block -> Name,Block -> Bytes);
                AddClass(Column,0,"MSDOS",0l - Block -> Bytes); /* out of the system's */
                }
        else if (FREE(Block) || Block -> Seg + 1 == MemPsp)
                FreeBytes[Column] += Block -> Bytes;
        else if (Block -> Owner == 0 || Block -> Owner == MemPsp)
                AddClass(Column,0,"MSDOS",Block -> Bytes);
        else    AddClass(Column,Block -> Owner,Block -> Name,Block -> Bytes);
}

static void ClassRow(Name,Low,High)
char *Name;
unsigned long Low;
unsigned long High;
{
        Put("  ",0);
        Put(Name,-8);
        PutSize(Low + High,10,8);
        PutSize(Low,11,8);
        PutSize(High,11,8);
        Line("");
}

static void DisplayClasses()
{
        int i;

        Line("");
        Line("Modules using memory below 1 MB:");
        Line("");
        Line("  Name           Total       =   Conventional   +   Upper Memory");
        Line("  --------  ----------------   ----------------   ----------------");
        for (i = 0; i < ClassCount; i++)
                ClassRow(Class[i].Name,Class[i].Bytes[CONV],Class[i].Bytes[UPPER]);
        ClassRow("Free",FreeBytes[CONV],FreeBytes[UPPER]);
}

/*---------------------------------------------------------------------------*/
/* The summary: in kilobytes for MEM, in bytes for /CLASSIFY and /DEBUG.    */
static void SummaryRow(Name,Total,Free)
char *Name;
unsigned long Total;
unsigned long Free;
{
        unsigned long Column[3];
        int i;

        Column[0] = Total;
        Column[1] = Total - Free;
        Column[2] = Free;
        if (Report != NUL) Put("  ",0);
        Put(Name,Report != NUL ? -15 : -17);
        for (i = 0; i < 3; i++)
                if (Report != NUL) Put(Number(Column[i]),13);
                else    {
                        Put(Kilobytes(Column[i]),i == 0 ? 7 : 9);
                        Put("K",0);
                        }
        Line("");
}

static void Amount(Name,Bytes)
char *Name;
unsigned long Bytes;
{
        char K[24];

        if (Report != NUL)
                {
                Put("  ",0);
                Put(Name,-35);
                PutSize(Bytes,11,9);
                }
        else    {
                Put(Name,-35);
                Put(Kilobytes(Bytes),6);
                sprintf(K,"(%s bytes)",Number(Bytes));
                Put("K ",0);
                Put(K,15);
                }
        Line("");
}

static void DisplaySummary()
{
        unsigned long Extended = (unsigned long) SysVarsPtr -> ExtendedMemory * 1024l;
        unsigned long Conventional = (unsigned long) ConvTop * 16l;
        unsigned long XmsFree = 0l;
        unsigned long EmsTotal, EmsFree;
        unsigned XmsVersion, XmsRevision;
        char   HaveXms;
        union  REGS Regs;
        char   *Indent = Report != NUL ? "  " : "";

        Regs.x.ax = 0x0800;
        Regs.x.bx = 0;
        HaveXms = xms_call(&Regs) != 0;
        if (HaveXms) XmsFree = (unsigned long) Regs.x.dx * 1024l;
        /* The upper memory blocks are extended memory at another address. */
        Extended = Extended > UpperBytes ? Extended - UpperBytes : 0l;

        Line("");
        if (Report != NUL)
                {
                Line("Memory Summary:");
                Line("");
                Line("  Type of Memory       Total   =    Used    +    Free");
                Line("  ----------------  ----------   ----------   ----------");
                }
        else    {
                Line("Memory Type        Total  =   Used  +   Free");
                Line("----------------  -------   -------   -------");
                }
        SummaryRow("Conventional",Conventional,FreeBytes[CONV]);
        SummaryRow("Upper",UpperBytes,FreeBytes[UPPER]);
        SummaryRow("Reserved",RESERVED,0l);
        SummaryRow("Extended (XMS)",Extended,XmsFree);
        if (Report != NUL)
                Line("  ----------------  ----------   ----------   ----------");
        else    Line("----------------  -------   -------   -------");
        SummaryRow("Total memory",Conventional + UpperBytes + RESERVED + Extended,
                   FreeBytes[CONV] + FreeBytes[UPPER] + XmsFree);
        Line("");
        SummaryRow("Total under 1 MB",Conventional + UpperBytes,
                   FreeBytes[CONV] + FreeBytes[UPPER]);
        Line("");

        if (EMSInstalled())
                {
                if (Report == 'D')
                        {
                        Rows += DisplayEMSDetail();
                        Line("");
                        }
                EMSPages(&EmsTotal,&EmsFree);
                Amount("Total Expanded (EMS)",EmsTotal);
                Amount("Free Expanded (EMS)",EmsFree);
                Line("");
                }

        if (Report == 'D') Amount("Memory accessible using Int 15h",ContiguousMemory());
        Amount("Largest executable program size",LargestBlock(FALSE));
        Amount("Largest free upper memory block",LargestBlock(TRUE));
        if (All)
                {
                Regs.x.ax = 0x4A01;     /* what DOS has left of its HMA */
                Regs.x.bx = 0;
                int86(0x2F,&Regs,&Regs);
                Amount("Available space in High Memory Area",(unsigned long) Regs.x.bx);
                }
        Put(Indent,0);
        if (DosInHma()) Line("CK-DOS is resident in the high memory area.");
        else if (HmaAvailable()) Line("The high memory area is available.");
        else    Line("");

        if (Report != 'D') return;
        if (HaveXms)
                {
                Regs.x.ax = 0;
                xms_call(&Regs);
                XmsVersion = Regs.x.ax;
                XmsRevision = Regs.x.bx;
                Line("");
                sprintf(Text,"  XMS version %2x.%02x; driver version %2x.%02x",
                        XmsVersion >> 8,XmsVersion & 0xFF,XmsRevision >> 8,XmsRevision & 0xFF);
                Line("");
                }
        if (EMSInstalled())
                {
                Regs.x.ax = 0x4600;
                int86(EMS,&Regs,&Regs);
                sprintf(Text,"  EMS version %2x.%x0",Regs.h.al >> 4,Regs.h.al & 0x0F);
                Line("");
                }
}

/*---------------------------------------------------------------------------*/
static void Refuse(Message,From,To)
char *Message;
char *From;
char *To;
{
        *To = NUL;
        fprintf(stderr,"%s - %s\n",Message,From);
        exit(1);
}

/* One of /C /D /F /M, with /A and /P beside them.  What follows an M that is
   not the end of the switch is the module name, as in 6.22.                */
static void ParseSwitches(At)
char *At;
{
        static struct { char *Word; char *Long; } Known[] = {
                { "/C","/CLASSIFY" }, { "/D","/DEBUG" }, { "/F","/FREE" },
                { "/M","/MODULE" }, { "/A","/ALL" }, { "/P","/PAGE" } };
        char *From = 0;                 /* where the last switch begins */
        char *End;
        char *Name;
        char Saved;
        int  i;

        strupr(At);
        for (;;)
                {
                while (*At == BLANK || *At == TAB) At++;
                if (*At == CR || *At == NUL) return;
                if (*At == '/' || From == 0) From = At;
                for (End = At + 1; *End != BLANK && *End != TAB && *End != CR && *End != '/'; End++);
                if (*At != '/') Refuse("Invalid keyword",From,End);

                for (i = 0; i < 6 && Known[i].Word[1] != At[1]; i++);
                if (i == 6) Refuse("Invalid switch",At,At + 2);
                if (i < 4 ? Report != NUL : i == 4 ? All : Page)
                        Refuse("Too many parameters",At,At + 2);
                Saved = *End;
                *End = NUL;
                if (i != 3 && strcmp(At,Known[i].Word) != 0 && strcmp(At,Known[i].Long) != 0)
                        Refuse("Invalid keyword",From,End);
                if (i == 4) All = TRUE;
                else if (i == 5) Page = TRUE;
                else    Report = At[1];
                if (i == 3)
                        {
                        Name = At + (strncmp(At,"/MODULE",7) == 0 ? 7 : 2);
                        *End = Saved;
                        while (*Name == BLANK || *Name == TAB || *Name == ':') Name++;
                        for (End = Name; *End != BLANK && *End != TAB && *End != CR && *End != '/'; End++);
                        if (End == Name)
                                {
                                fprintf(stderr,"Required parameter missing - module name\n");
                                exit(1);
                                }
                        Saved = *End;
                        *End = NUL;
                        strcpy(Module,Name);
                        }
                *End = Saved;
                At = End;
                }
}

void Mem6(Switches)
char *Switches;
{
        struct SREGS Regs;
        union  REGS In;

        ParseSwitches(Switches);
        segread(&Regs);
        In.x.ax = 0x3800;
        In.x.dx = (unsigned) &Country;
        intdosx(&In,&In,&Regs);

        LinkUmbs();
        if (Report == 'M') DisplayModule();
        else if (Report == 'F') DisplayFree();
        else    {
                if (Report == 'D')
                        {
                        Line("");
                        Line("Conventional Memory Detail:");
                        Line("");
                        Line("  Segment               Total        Name         Type");
                        Line("  -------          ----------------  -----------  --------");
                        Walk(Detail);
                        }
                Walk(ClassPart);
                if (Report == 'C') DisplayClasses();
                DisplaySummary();
                }
        UnlinkUmbs();
}
