/* What MEM.C (MEM of MS-DOS 5) and MEM6.C (MEM of MS-DOS 6.22) share. */

        struct  DEVICEHEADER {
                struct DEVICEHEADER far *NextDeviceHeader;
                unsigned                Attributes;
                unsigned                Strategy;
                unsigned                Interrupt;
                char                    Name[8];
                };

        struct  SYSIVAR {
                char far *DpbChain;
                char far *SftChain;
                char far *Clock;
                char far *Con;
                unsigned  MaxSectorSize;
                char far *BufferChain;
                char far *CdsList;
                char far *FcbChain;
                unsigned  FcbKeepCount;
                unsigned char BlockDeviceCount;
                char      CdsCount;
                struct DEVICEHEADER far *DeviceDriverChain;
                unsigned  NullDeviceAttributes;
                unsigned  NullDeviceStrategyEntryPoint;
                unsigned  NullDeviceInterruptEntryPoint;
                char      NullDeviceName[8];
                char far *SetverTable;      /* +34h */
                unsigned  A20FixupOffset;   /* +38h */
                unsigned  HmaPsp;           /* +3Ah */
                unsigned  BufferValues;     /* +3Ch */
                unsigned  BufferValues2;    /* +3Eh */
                char      BootDrive;        /* +40h */
                char      MoveType;         /* +41h */
                unsigned  ExtendedMemory;   /* +42h */
                };

/*컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴�*/

        struct  ARENA    {
                char     Signature;
                unsigned Owner;
                unsigned Paragraphs;
                char     Dummy[3];
                char     OwnerName[8];
                };

/*컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴컴�*/

#define FALSE    (char)(1==0)
#define TRUE     !(FALSE)
#define CR       '\x0d'
#define LF       '\x0a'
#define NUL      (char) '\0'
#define TAB      '\x09'
#define BLANK   ' '

#define IsSystemCode(a) ((a) -> OwnerName[0] == 'S' && (a) -> OwnerName[1] == 'C')

extern unsigned far *ArenaHeadPtr;
extern struct SYSIVAR far *SysVarsPtr;
extern unsigned MemPsp;                 /* MEM's PSP */
extern unsigned ConvTop;                /* paragraph above conventional memory */
extern char     HaveUmbs;               /* UMBs linked for the walk */
extern int      BlockDeviceNumber;      /* drives named by DeviceName so far */

/* The two columns of a classification: conventional and upper memory. */
#define CONV    0
#define UPPER   1
#define MAXCLASS 32                     /* names listed; the rest are OTHERS */
struct CLASS {
        char     Name[9];
        unsigned Owner;                 /* PSP; 0 for a name of the system */
        unsigned long Bytes[2];
        };
extern struct CLASS Class[MAXCLASS];
extern int      ClassCount;
extern unsigned long FreeBytes[2];

char     *OwnerOf(struct ARENA far *);
char     *TypeOf(struct ARENA far *);
char     *DeviceName(struct DEVICEHEADER far *);
void     AddClass(int,unsigned,char *,unsigned long);
unsigned long LargestBlock(char);
void     LinkUmbs(void);
void     UnlinkUmbs(void);
char     EMSInstalled(void);
int      DisplayEMSDetail(void);
void     EMSPages(unsigned long *,unsigned long *);
char     DosInHma(void);
char     HmaAvailable(void);
unsigned long ContiguousMemory(void);
extern unsigned xms_call(union REGS *);

void     Mem6(char *);                  /* MEM6.C */
