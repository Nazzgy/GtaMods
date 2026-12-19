#pragma once
#include "session.hpp"
#include <windows.h>
#include <objidl.h>
#include <gdiplus.h>
namespace lab {
constexpr int panelW=900, panelH=700;
void drawPanel(Gdiplus::Graphics& g,const Session& panel);
}
