/// The texts of Flutter's own widgets (the menu of selected text, the date picker, what screen readers are told) in the
/// two languages of the app. The package `flutter_localizations` has them in 82, and all of them end up in the app:
/// 0.6 MB of code. The texts here are its own: `test/flutter_texts_test.dart` compares every one of them, and every
/// date, with that package.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// What `MaterialApp.localizationsDelegates` takes.
const List<LocalizationsDelegate<dynamic>> flutterTexts = [
  _Texts<MaterialLocalizations>(EnglishMaterial(), VietnameseMaterial()),
  _Texts<CupertinoLocalizations>(DefaultCupertinoLocalizations(), VietnameseCupertino()),
  _Texts<WidgetsLocalizations>(DefaultWidgetsLocalizations(), VietnameseWidgets()),
];

class _Texts<T> extends LocalizationsDelegate<T> {
  const _Texts(this.english, this.vietnamese);

  final T english, vietnamese;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<T> load(Locale locale) => SynchronousFuture<T>(locale.languageCode == 'vi' ? vietnamese : english);

  @override
  bool shouldReload(_Texts<T> old) => false;
}

/// The English texts, which Flutter has without any package. Two are said the way the package says them.
class EnglishMaterial extends DefaultMaterialLocalizations {
  const EnglishMaterial();

  @override
  String formatCompactDate(DateTime date) => '${date.month}/${date.day}/${date.year}';
  @override
  String licensesPackageDetailText(int licenseCount) => switch (licenseCount) {
    0 => 'No licenses',
    1 => '1 license',
    _ => '${formatDecimal(licenseCount)} licenses',
  };
}

// The classes below implement, not extend: a text that a newer Flutter adds is then an error of the compiler, not a word
// of English in the middle of Vietnamese.

class VietnameseMaterial implements MaterialLocalizations {
  const VietnameseMaterial();

  /// Monday first, as `DateTime.weekday` counts.
  static const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];
  static const _shortWeekdays = ['Th 2', 'Th 3', 'Th 4', 'Th 5', 'Th 6', 'Th 7', 'CN'];

  @override
  List<String> get narrowWeekdays => const ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'];
  @override
  int get firstDayOfWeekIndex => 1;

  @override
  String formatYear(DateTime date) => '${date.year}';
  @override
  String formatCompactDate(DateTime date) => '${date.day}/${date.month}/${date.year}';
  @override
  String formatShortDate(DateTime date) => '${formatShortMonthDay(date)}, ${date.year}';
  @override
  String formatMediumDate(DateTime date) => '${_shortWeekdays[date.weekday - 1]}, ${formatShortMonthDay(date)}';
  @override
  String formatFullDate(DateTime date) =>
      '${_weekdays[date.weekday - 1]}, ${date.day} tháng ${date.month}, ${date.year}';
  @override
  String formatMonthYear(DateTime date) => 'tháng ${date.month} năm ${date.year}';
  @override
  String formatShortMonthDay(DateTime date) => '${date.day} thg ${date.month}';

  @override
  DateTime? parseCompactDate(String? inputString) {
    final parts = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{1,4})$').firstMatch(inputString ?? '');
    if (parts == null) return null;
    final day = int.parse(parts[1]!), month = int.parse(parts[2]!), year = int.parse(parts[3]!);
    final date = DateTime(year, month, day);
    // A day that the month does not have would have become one of the next month
    return date.day == day && date.month == month ? date : null;
  }

  @override
  String formatDecimal(int number) => '$number'.replaceAllMapped(RegExp(r'\d(?=(\d{3})+$)'), (digit) => '${digit[0]}.');

  @override
  TimeOfDayFormat timeOfDayFormat({bool alwaysUse24HourFormat = false}) => TimeOfDayFormat.HH_colon_mm;
  @override
  String formatHour(TimeOfDay timeOfDay, {bool alwaysUse24HourFormat = false}) => '${timeOfDay.hour}'.padLeft(2, '0');
  @override
  String formatMinute(TimeOfDay timeOfDay) => '${timeOfDay.minute}'.padLeft(2, '0');
  @override
  String formatTimeOfDay(TimeOfDay timeOfDay, {bool alwaysUse24HourFormat = false}) =>
      '${formatHour(timeOfDay)}:${formatMinute(timeOfDay)}';

  @override
  ScriptCategory get scriptCategory => ScriptCategory.englishLike;

  @override
  String aboutListTileTitle(String applicationName) => 'Giới thiệu về $applicationName';
  @override
  String licensesPackageDetailText(int licenseCount) =>
      licenseCount == 0 ? 'No licenses' : '${formatDecimal(licenseCount)} giấy phép';
  @override
  String pageRowsInfoTitle(int firstRow, int lastRow, int rowCount, bool rowCountIsApproximate) =>
      '${formatDecimal(firstRow)}–${formatDecimal(lastRow)} trong tổng số ${rowCountIsApproximate ? 'khoảng ' : ''}'
      '${formatDecimal(rowCount)}';
  @override
  String tabLabel({required int tabIndex, required int tabCount}) =>
      'Tab ${formatDecimal(tabIndex)} trong tổng số ${formatDecimal(tabCount)}';
  @override
  String selectedRowCountTitle(int selectedRowCount) => 'Đã chọn ${formatDecimal(selectedRowCount)} mục';
  @override
  String remainingTextFieldCharacterCount(int remaining) => 'Còn lại ${formatDecimal(remaining)} ký tự';
  @override
  String scrimOnTapHint(String modalRouteContentName) => 'Đóng $modalRouteContentName';
  @override
  String dateRangeStartDateSemanticLabel(String formattedDate) => 'Ngày bắt đầu $formattedDate';
  @override
  String dateRangeEndDateSemanticLabel(String formattedDate) => 'Ngày kết thúc $formattedDate';

  @override
  String get openAppDrawerTooltip => 'Mở menu di chuyển';
  @override
  String get backButtonTooltip => 'Quay lại';
  @override
  String get clearButtonTooltip => 'Xoá văn bản';
  @override
  String get closeButtonTooltip => 'Đóng';
  @override
  String get deleteButtonTooltip => 'Xóa';
  @override
  String get moreButtonTooltip => 'Thêm';
  @override
  String get nextMonthTooltip => 'Tháng sau';
  @override
  String get previousMonthTooltip => 'Tháng trước';
  @override
  String get firstPageTooltip => 'Trang đầu';
  @override
  String get lastPageTooltip => 'Trang cuối';
  @override
  String get nextPageTooltip => 'Trang tiếp theo';
  @override
  String get previousPageTooltip => 'Trang trước';
  @override
  String get showMenuTooltip => 'Hiển thị menu';
  @override
  String get licensesPageTitle => 'Giấy phép';
  @override
  String get rowsPerPageTitle => 'Số hàng mỗi trang:';
  @override
  String get cancelButtonLabel => 'Huỷ';
  @override
  String get closeButtonLabel => 'Đóng';
  @override
  String get continueButtonLabel => 'Tiếp tục';
  @override
  String get copyButtonLabel => 'Sao chép';
  @override
  String get cutButtonLabel => 'Cắt';
  @override
  String get scanTextButtonLabel => 'Quét văn bản';
  @override
  String get okButtonLabel => 'OK';
  @override
  String get pasteButtonLabel => 'Dán';
  @override
  String get selectAllButtonLabel => 'Chọn tất cả';
  @override
  String get lookUpButtonLabel => 'Tra cứu';
  @override
  String get searchWebButtonLabel => 'Tìm kiếm trên web';
  @override
  String get shareButtonLabel => 'Chia sẻ';
  @override
  String get viewLicensesButtonLabel => 'Xem giấy phép';
  @override
  String get anteMeridiemAbbreviation => 'SÁNG';
  @override
  String get postMeridiemAbbreviation => 'CHIỀU';
  @override
  String get timePickerHourModeAnnouncement => 'Chọn giờ';
  @override
  String get timePickerMinuteModeAnnouncement => 'Chọn phút';
  @override
  String get modalBarrierDismissLabel => 'Bỏ qua';
  @override
  String get menuDismissLabel => 'Đóng trình đơn';
  @override
  String get drawerLabel => 'Menu di chuyển';
  @override
  String get popupMenuLabel => 'Menu bật lên';
  @override
  String get menuBarMenuLabel => 'Trình đơn của thanh trình đơn';
  @override
  String get dialogLabel => 'Hộp thoại';
  @override
  String get alertDialogLabel => 'Thông báo';
  @override
  String get searchFieldLabel => 'Tìm kiếm';
  @override
  String get currentDateLabel => 'Hôm nay';
  @override
  String get selectedDateLabel => 'Đã chọn';
  @override
  String get scrimLabel => 'Scrim';
  @override
  String get bottomSheetLabel => 'Bảng dưới cùng';
  @override
  String get dateSeparator => '/';
  @override
  String get dateHelpText => 'mm/dd/yyyy';
  @override
  String get selectYearSemanticsLabel => 'Chọn năm';
  @override
  String get unspecifiedDate => 'Ngày';
  @override
  String get unspecifiedDateRange => 'Phạm vi ngày';
  @override
  String get dateInputLabel => 'Nhập ngày';
  @override
  String get dateRangeStartLabel => 'Ngày bắt đầu';
  @override
  String get dateRangeEndLabel => 'Ngày kết thúc';
  @override
  String get invalidDateFormatLabel => 'Định dạng không hợp lệ.';
  @override
  String get invalidDateRangeLabel => 'Phạm vi không hợp lệ.';
  @override
  String get dateOutOfRangeLabel => 'Ngoài phạm vi.';
  @override
  String get saveButtonLabel => 'Lưu';
  @override
  String get datePickerHelpText => 'Chọn ngày';
  @override
  String get dateRangePickerHelpText => 'Chọn phạm vi';
  @override
  String get calendarModeButtonLabel => 'Chuyển sang lịch';
  @override
  String get inputDateModeButtonLabel => 'Chuyển sang chế độ nhập';
  @override
  String get timePickerDialHelpText => 'Chọn thời gian';
  @override
  String get timePickerInputHelpText => 'Nhập thời gian';
  @override
  String get timePickerHourLabel => 'Giờ';
  @override
  String get timePickerMinuteLabel => 'Phút';
  @override
  String get invalidTimeLabel => 'Nhập thời gian hợp lệ';
  @override
  String get dialModeButtonLabel => 'Chuyển sang chế độ chọn mặt đồng hồ';
  @override
  String get inputTimeModeButtonLabel => 'Chuyển sang chế độ nhập văn bản';
  @override
  String get signedInLabel => 'Đã đăng nhập';
  @override
  String get hideAccountsLabel => 'Ẩn tài khoản';
  @override
  String get showAccountsLabel => 'Hiển thị tài khoản';
  @override
  String get reorderItemToStart => 'Di chuyển lên đầu danh sách';
  @override
  String get reorderItemToEnd => 'Di chuyển xuống cuối danh sách';
  @override
  String get reorderItemUp => 'Di chuyển lên';
  @override
  String get reorderItemDown => 'Di chuyển xuống';
  @override
  String get reorderItemLeft => 'Di chuyển sang trái';
  @override
  String get reorderItemRight => 'Di chuyển sang phải';
  @override
  String get expandedIconTapHint => 'Thu gọn';
  @override
  String get collapsedIconTapHint => 'Mở rộng';
  @override
  String get expansionTileExpandedHint => 'nhấn đúp để thu gọn';
  @override
  String get expansionTileCollapsedHint => 'nhấn đúp để mở rộng';
  @override
  String get expansionTileExpandedTapHint => 'Thu gọn';
  @override
  String get expansionTileCollapsedTapHint => 'Mở rộng để xem thêm chi tiết';
  @override
  String get expandedHint => 'Đã thu gọn';
  @override
  String get collapsedHint => 'Đã mở rộng';
  @override
  String get refreshIndicatorSemanticLabel => 'Làm mới';
  @override
  String get keyboardKeyAlt => 'Alt';
  @override
  String get keyboardKeyAltGraph => 'AltGr';
  @override
  String get keyboardKeyBackspace => 'Backspace';
  @override
  String get keyboardKeyCapsLock => 'Caps Lock';
  @override
  String get keyboardKeyChannelDown => 'Giảm kênh';
  @override
  String get keyboardKeyChannelUp => 'Tăng kênh';
  @override
  String get keyboardKeyControl => 'Ctrl';
  @override
  String get keyboardKeyDelete => 'Del';
  @override
  String get keyboardKeyEject => 'Eject';
  @override
  String get keyboardKeyEnd => 'End';
  @override
  String get keyboardKeyEscape => 'Esc';
  @override
  String get keyboardKeyFn => 'Fn';
  @override
  String get keyboardKeyHome => 'Home';
  @override
  String get keyboardKeyInsert => 'Insert';
  @override
  String get keyboardKeyMeta => 'Meta';
  @override
  String get keyboardKeyMetaMacOs => 'Command';
  @override
  String get keyboardKeyMetaWindows => 'Win';
  @override
  String get keyboardKeyNumLock => 'Num Lock';
  @override
  String get keyboardKeyNumpad1 => 'Phím số 1';
  @override
  String get keyboardKeyNumpad2 => 'Phím số 2';
  @override
  String get keyboardKeyNumpad3 => 'Phím số 3';
  @override
  String get keyboardKeyNumpad4 => 'Phím số 4';
  @override
  String get keyboardKeyNumpad5 => 'Phím số 5';
  @override
  String get keyboardKeyNumpad6 => 'Phím số 6';
  @override
  String get keyboardKeyNumpad7 => 'Phím số 7';
  @override
  String get keyboardKeyNumpad8 => 'Phím số 8';
  @override
  String get keyboardKeyNumpad9 => 'Phím số 9';
  @override
  String get keyboardKeyNumpad0 => 'Phím số 0';
  @override
  String get keyboardKeyNumpadAdd => 'Phím +';
  @override
  String get keyboardKeyNumpadComma => 'Phím ,';
  @override
  String get keyboardKeyNumpadDecimal => 'Phím .';
  @override
  String get keyboardKeyNumpadDivide => 'Phím /';
  @override
  String get keyboardKeyNumpadEnter => 'Phím Enter';
  @override
  String get keyboardKeyNumpadEqual => 'Phím =';
  @override
  String get keyboardKeyNumpadMultiply => 'Phím *';
  @override
  String get keyboardKeyNumpadParenLeft => 'Phím (';
  @override
  String get keyboardKeyNumpadParenRight => 'Phím )';
  @override
  String get keyboardKeyNumpadSubtract => 'Phím -';
  @override
  String get keyboardKeyPageDown => 'PgDown';
  @override
  String get keyboardKeyPageUp => 'PgUp';
  @override
  String get keyboardKeyPower => 'Nguồn';
  @override
  String get keyboardKeyPowerOff => 'Tắt nguồn';
  @override
  String get keyboardKeyPrintScreen => 'Print Screen';
  @override
  String get keyboardKeyScrollLock => 'Scroll Lock';
  @override
  String get keyboardKeySelect => 'Select';
  @override
  String get keyboardKeyShift => 'Shift';
  @override
  String get keyboardKeySpace => 'Phím cách';
}

class VietnameseCupertino implements CupertinoLocalizations {
  const VietnameseCupertino();

  @override
  String datePickerYear(int yearIndex) => '$yearIndex';
  @override
  String datePickerMonth(int monthIndex) => 'tháng $monthIndex';
  @override
  String datePickerStandaloneMonth(int monthIndex) => 'Tháng $monthIndex';
  @override
  String datePickerDayOfMonth(int dayIndex, [int? weekDay]) =>
      weekDay == null ? '$dayIndex' : '${VietnameseMaterial._shortWeekdays[weekDay - 1]} $dayIndex';
  @override
  String datePickerMediumDate(DateTime date) =>
      '${VietnameseMaterial._shortWeekdays[date.weekday - 1]}, ${date.day} thg ${date.month}';
  @override
  String datePickerHour(int hour) => '$hour'.padLeft(2, '0');
  @override
  String datePickerHourSemanticsLabel(int hour) => '$hour giờ';
  @override
  String datePickerMinute(int minute) => '$minute'.padLeft(2, '0');
  @override
  String datePickerMinuteSemanticsLabel(int minute) => '$minute phút';
  @override
  DatePickerDateOrder get datePickerDateOrder => DatePickerDateOrder.dmy;
  @override
  DatePickerDateTimeOrder get datePickerDateTimeOrder => DatePickerDateTimeOrder.date_time_dayPeriod;
  @override
  String tabSemanticsLabel({required int tabIndex, required int tabCount}) => 'Thẻ $tabIndex/$tabCount';
  @override
  String timerPickerHour(int hour) => datePickerHour(hour);
  @override
  String timerPickerMinute(int minute) => '$minute';
  @override
  String timerPickerSecond(int second) => '$second';
  @override
  String timerPickerHourLabel(int hour) => 'giờ';
  @override
  List<String> get timerPickerHourLabels => const ['giờ', 'giờ'];
  @override
  String timerPickerMinuteLabel(int minute) => 'phút';
  @override
  List<String> get timerPickerMinuteLabels => const ['phút', 'phút'];
  @override
  String timerPickerSecondLabel(int second) => 'giây';
  @override
  List<String> get timerPickerSecondLabels => const ['giây', 'giây'];

  @override
  String get anteMeridiemAbbreviation => 'SÁNG';
  @override
  String get postMeridiemAbbreviation => 'CHIỀU';
  @override
  String get todayLabel => 'Hôm nay';
  @override
  String get alertDialogLabel => 'Thông báo';
  @override
  String get cutButtonLabel => 'Cắt';
  @override
  String get copyButtonLabel => 'Sao chép';
  @override
  String get pasteButtonLabel => 'Dán';
  @override
  String get clearButtonLabel => 'Xoá';
  @override
  String get noSpellCheckReplacementsLabel => 'Không tìm thấy phương án thay thế';
  @override
  String get selectAllButtonLabel => 'Chọn tất cả';
  @override
  String get lookUpButtonLabel => 'Tra cứu';
  @override
  String get searchWebButtonLabel => 'Tìm kiếm trên web';
  @override
  String get shareButtonLabel => 'Chia sẻ...';
  @override
  String get searchTextFieldPlaceholderLabel => 'Tìm kiếm';
  @override
  String get modalBarrierDismissLabel => 'Bỏ qua';
  @override
  String get menuDismissLabel => 'Đóng trình đơn';
  @override
  String get cancelButtonLabel => 'Huỷ';
  @override
  String get backButtonLabel => 'Quay lại';
  @override
  String get expansionTileExpandedHint => 'nhấn đúp để thu gọn';
  @override
  String get expansionTileCollapsedHint => 'nhấn đúp để mở rộng';
  @override
  String get expansionTileExpandedTapHint => 'Thu gọn';
  @override
  String get expansionTileCollapsedTapHint => 'Mở rộng để xem thêm chi tiết';
  @override
  String get expandedHint => 'Đã thu gọn';
  @override
  String get collapsedHint => 'Đã mở rộng';
}

class VietnameseWidgets implements WidgetsLocalizations {
  const VietnameseWidgets();

  @override
  TextDirection get textDirection => TextDirection.ltr;
  @override
  String get reorderItemToStart => 'Di chuyển lên đầu danh sách';
  @override
  String get reorderItemToEnd => 'Di chuyển xuống cuối danh sách';
  @override
  String get reorderItemUp => 'Di chuyển lên';
  @override
  String get reorderItemDown => 'Di chuyển xuống';
  @override
  String get reorderItemLeft => 'Di chuyển sang trái';
  @override
  String get reorderItemRight => 'Di chuyển sang phải';
  @override
  String get searchResultsFound => 'Có kết quả tìm kiếm';
  @override
  String get noResultsFound => 'Không tìm thấy kết quả';
  @override
  String get copyButtonLabel => 'Sao chép';
  @override
  String get cutButtonLabel => 'Cắt';
  @override
  String get pasteButtonLabel => 'Dán';
  @override
  String get selectAllButtonLabel => 'Chọn tất cả';
  @override
  String get lookUpButtonLabel => 'Tra cứu';
  @override
  String get searchWebButtonLabel => 'Tìm kiếm trên web';
  @override
  String get shareButtonLabel => 'Chia sẻ';
  @override
  String get radioButtonUnselectedLabel => 'Chưa chọn';
}
