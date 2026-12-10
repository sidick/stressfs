/* ci/m5/pfs-format.c -- run RunProg:pfsformat with its "Press enter" prompt answered from
 * RunProg:yes.txt (same trick as sqlite's research/phase0/fsprobe.c does for Format).
 * usage: pfs-format DEVICE NAME   e.g. pfs-format PFS0: Work */
#include <proto/dos.h>
#include <dos/dostags.h>
#include <stdio.h>

int main(int argc, char **argv)
{
	char cmd[200];
	BPTR in;
	LONG rc;

	if (argc < 3) {
		printf("usage: pfs-format DEVICE NAME\n");
		return 10;
	}
	in = Open((STRPTR)"RunProg:yes.txt", MODE_OLDFILE);
	sprintf(cmd, "RunProg:pfsformat DEVICE=%s NAME=%s QUICK NOICONS", argv[1], argv[2]);
	rc = SystemTags((STRPTR)cmd, SYS_Input, in, SYS_Output, Output(), TAG_DONE);
	printf("pfs-format: %s -> %ld\n", cmd, (long)rc);
	if (in)
		Close(in);
	return rc ? 10 : 0;
}
