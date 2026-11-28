#ifndef Bridge_h
#define Bridge_h
int  MobiGLFWStart(double w, double h, double scale);
void MobiGLFWMakeCurrent(void);
void MobiGLFWSwap(void);
int  MobiGLFWPaint(double r, double g, double b);
const char *MobiGLFWGLInfo(int which);
#endif
