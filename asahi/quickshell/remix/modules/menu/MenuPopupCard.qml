import QtQuick
import "../../"

// The surface of every popup card (bar popups, tray, calendar, notification sheet, OSD, Touch ID, prompts, tooltip):
// one place for fill, corner and rim. Starts at opacity 0: MenuPopIn fades it in, MenuPopOut out, and the owner keeps
// its window mapped while `visible: open || card.opacity > 0`. SysPanel clips (ClippingRectangle) and repeats these.
Rectangle {
  color: Style.m3surfaceSolid
  radius: Style.menuRadiusLg
  border.color: Style.popupBorder
  border.width: Style.popupBorderWidth
  opacity: 0
}
