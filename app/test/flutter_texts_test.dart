import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/flutter_texts.dart';

/// Every day of three years, one of them a leap year.
final days = [for (var i = 0; i < 365 * 3 + 1; i++) DateTime(2024, 1, 1 + i)];

const numbers = [0, 1, 2, 5, 11, 21, 999, 1000, 12345, 1234567, -12, -1234];

/// More than the app ever counts to in a text: past this only the plain numbers are compared.
const counts = [0, 1, 2, 5, 11, 21, 999];

/// Everything each kind of texts can say, by name.
// The texts for moving an item are also asked of the material ones, by the widgets that have not moved on
// ignore_for_file: deprecated_member_use
Map<String, Object?> material(MaterialLocalizations l) => {
  'openAppDrawerTooltip': l.openAppDrawerTooltip,
  'backButtonTooltip': l.backButtonTooltip,
  'clearButtonTooltip': l.clearButtonTooltip,
  'closeButtonTooltip': l.closeButtonTooltip,
  'deleteButtonTooltip': l.deleteButtonTooltip,
  'moreButtonTooltip': l.moreButtonTooltip,
  'nextMonthTooltip': l.nextMonthTooltip,
  'previousMonthTooltip': l.previousMonthTooltip,
  'firstPageTooltip': l.firstPageTooltip,
  'lastPageTooltip': l.lastPageTooltip,
  'nextPageTooltip': l.nextPageTooltip,
  'previousPageTooltip': l.previousPageTooltip,
  'showMenuTooltip': l.showMenuTooltip,
  'licensesPageTitle': l.licensesPageTitle,
  'rowsPerPageTitle': l.rowsPerPageTitle,
  'cancelButtonLabel': l.cancelButtonLabel,
  'closeButtonLabel': l.closeButtonLabel,
  'continueButtonLabel': l.continueButtonLabel,
  'copyButtonLabel': l.copyButtonLabel,
  'cutButtonLabel': l.cutButtonLabel,
  'scanTextButtonLabel': l.scanTextButtonLabel,
  'okButtonLabel': l.okButtonLabel,
  'pasteButtonLabel': l.pasteButtonLabel,
  'selectAllButtonLabel': l.selectAllButtonLabel,
  'lookUpButtonLabel': l.lookUpButtonLabel,
  'searchWebButtonLabel': l.searchWebButtonLabel,
  'shareButtonLabel': l.shareButtonLabel,
  'viewLicensesButtonLabel': l.viewLicensesButtonLabel,
  'anteMeridiemAbbreviation': l.anteMeridiemAbbreviation,
  'postMeridiemAbbreviation': l.postMeridiemAbbreviation,
  'timePickerHourModeAnnouncement': l.timePickerHourModeAnnouncement,
  'timePickerMinuteModeAnnouncement': l.timePickerMinuteModeAnnouncement,
  'modalBarrierDismissLabel': l.modalBarrierDismissLabel,
  'menuDismissLabel': l.menuDismissLabel,
  'drawerLabel': l.drawerLabel,
  'popupMenuLabel': l.popupMenuLabel,
  'menuBarMenuLabel': l.menuBarMenuLabel,
  'dialogLabel': l.dialogLabel,
  'alertDialogLabel': l.alertDialogLabel,
  'searchFieldLabel': l.searchFieldLabel,
  'currentDateLabel': l.currentDateLabel,
  'selectedDateLabel': l.selectedDateLabel,
  'scrimLabel': l.scrimLabel,
  'bottomSheetLabel': l.bottomSheetLabel,
  'scriptCategory': l.scriptCategory,
  'narrowWeekdays': l.narrowWeekdays,
  'firstDayOfWeekIndex': l.firstDayOfWeekIndex,
  'dateSeparator': l.dateSeparator,
  'dateHelpText': l.dateHelpText,
  'selectYearSemanticsLabel': l.selectYearSemanticsLabel,
  'unspecifiedDate': l.unspecifiedDate,
  'unspecifiedDateRange': l.unspecifiedDateRange,
  'dateInputLabel': l.dateInputLabel,
  'dateRangeStartLabel': l.dateRangeStartLabel,
  'dateRangeEndLabel': l.dateRangeEndLabel,
  'invalidDateFormatLabel': l.invalidDateFormatLabel,
  'invalidDateRangeLabel': l.invalidDateRangeLabel,
  'dateOutOfRangeLabel': l.dateOutOfRangeLabel,
  'saveButtonLabel': l.saveButtonLabel,
  'datePickerHelpText': l.datePickerHelpText,
  'dateRangePickerHelpText': l.dateRangePickerHelpText,
  'calendarModeButtonLabel': l.calendarModeButtonLabel,
  'inputDateModeButtonLabel': l.inputDateModeButtonLabel,
  'timePickerDialHelpText': l.timePickerDialHelpText,
  'timePickerInputHelpText': l.timePickerInputHelpText,
  'timePickerHourLabel': l.timePickerHourLabel,
  'timePickerMinuteLabel': l.timePickerMinuteLabel,
  'invalidTimeLabel': l.invalidTimeLabel,
  'dialModeButtonLabel': l.dialModeButtonLabel,
  'inputTimeModeButtonLabel': l.inputTimeModeButtonLabel,
  'signedInLabel': l.signedInLabel,
  'hideAccountsLabel': l.hideAccountsLabel,
  'showAccountsLabel': l.showAccountsLabel,
  'reorderItemToStart': l.reorderItemToStart,
  'reorderItemToEnd': l.reorderItemToEnd,
  'reorderItemUp': l.reorderItemUp,
  'reorderItemDown': l.reorderItemDown,
  'reorderItemLeft': l.reorderItemLeft,
  'reorderItemRight': l.reorderItemRight,
  'expandedIconTapHint': l.expandedIconTapHint,
  'collapsedIconTapHint': l.collapsedIconTapHint,
  'expansionTileExpandedHint': l.expansionTileExpandedHint,
  'expansionTileCollapsedHint': l.expansionTileCollapsedHint,
  'expansionTileExpandedTapHint': l.expansionTileExpandedTapHint,
  'expansionTileCollapsedTapHint': l.expansionTileCollapsedTapHint,
  'expandedHint': l.expandedHint,
  'collapsedHint': l.collapsedHint,
  'refreshIndicatorSemanticLabel': l.refreshIndicatorSemanticLabel,
  'keyboardKeyAlt': l.keyboardKeyAlt,
  'keyboardKeyAltGraph': l.keyboardKeyAltGraph,
  'keyboardKeyBackspace': l.keyboardKeyBackspace,
  'keyboardKeyCapsLock': l.keyboardKeyCapsLock,
  'keyboardKeyChannelDown': l.keyboardKeyChannelDown,
  'keyboardKeyChannelUp': l.keyboardKeyChannelUp,
  'keyboardKeyControl': l.keyboardKeyControl,
  'keyboardKeyDelete': l.keyboardKeyDelete,
  'keyboardKeyEject': l.keyboardKeyEject,
  'keyboardKeyEnd': l.keyboardKeyEnd,
  'keyboardKeyEscape': l.keyboardKeyEscape,
  'keyboardKeyFn': l.keyboardKeyFn,
  'keyboardKeyHome': l.keyboardKeyHome,
  'keyboardKeyInsert': l.keyboardKeyInsert,
  'keyboardKeyMeta': l.keyboardKeyMeta,
  'keyboardKeyMetaMacOs': l.keyboardKeyMetaMacOs,
  'keyboardKeyMetaWindows': l.keyboardKeyMetaWindows,
  'keyboardKeyNumLock': l.keyboardKeyNumLock,
  'keyboardKeyNumpad1': l.keyboardKeyNumpad1,
  'keyboardKeyNumpad2': l.keyboardKeyNumpad2,
  'keyboardKeyNumpad3': l.keyboardKeyNumpad3,
  'keyboardKeyNumpad4': l.keyboardKeyNumpad4,
  'keyboardKeyNumpad5': l.keyboardKeyNumpad5,
  'keyboardKeyNumpad6': l.keyboardKeyNumpad6,
  'keyboardKeyNumpad7': l.keyboardKeyNumpad7,
  'keyboardKeyNumpad8': l.keyboardKeyNumpad8,
  'keyboardKeyNumpad9': l.keyboardKeyNumpad9,
  'keyboardKeyNumpad0': l.keyboardKeyNumpad0,
  'keyboardKeyNumpadAdd': l.keyboardKeyNumpadAdd,
  'keyboardKeyNumpadComma': l.keyboardKeyNumpadComma,
  'keyboardKeyNumpadDecimal': l.keyboardKeyNumpadDecimal,
  'keyboardKeyNumpadDivide': l.keyboardKeyNumpadDivide,
  'keyboardKeyNumpadEnter': l.keyboardKeyNumpadEnter,
  'keyboardKeyNumpadEqual': l.keyboardKeyNumpadEqual,
  'keyboardKeyNumpadMultiply': l.keyboardKeyNumpadMultiply,
  'keyboardKeyNumpadParenLeft': l.keyboardKeyNumpadParenLeft,
  'keyboardKeyNumpadParenRight': l.keyboardKeyNumpadParenRight,
  'keyboardKeyNumpadSubtract': l.keyboardKeyNumpadSubtract,
  'keyboardKeyPageDown': l.keyboardKeyPageDown,
  'keyboardKeyPageUp': l.keyboardKeyPageUp,
  'keyboardKeyPower': l.keyboardKeyPower,
  'keyboardKeyPowerOff': l.keyboardKeyPowerOff,
  'keyboardKeyPrintScreen': l.keyboardKeyPrintScreen,
  'keyboardKeyScrollLock': l.keyboardKeyScrollLock,
  'keyboardKeySelect': l.keyboardKeySelect,
  'keyboardKeyShift': l.keyboardKeyShift,
  'keyboardKeySpace': l.keyboardKeySpace,
  for (final day in days) ...{
    '$day year': l.formatYear(day),
    '$day compact': l.formatCompactDate(day),
    '$day short': l.formatShortDate(day),
    '$day medium': l.formatMediumDate(day),
    '$day full': l.formatFullDate(day),
    '$day month and year': l.formatMonthYear(day),
    '$day month and day': l.formatShortMonthDay(day),
    '$day read back': l.parseCompactDate(l.formatCompactDate(day)),
  },
  for (final typed in const [
    null,
    '',
    '25/12/2026',
    '12/25/2026',
    '1/2/2026',
    '01/02/2026',
    '31/2/2026',
    '2/31/2026',
    '29/2/2024',
    '2/29/2024',
    '29/2/2026',
    '2/29/2026',
    '0/1/2026',
    '1/0/2026',
    '1/1',
    '1/1/2026/1',
    '1-1-2026',
    'a/b/c',
    '1/1/26 x',
  ])
    'typed "$typed"': l.parseCompactDate(typed),
  for (final number in numbers) 'number $number': l.formatDecimal(number),
  for (final count in counts) ...{
    '$count licences': l.licensesPackageDetailText(count),
    '$count rows chosen': l.selectedRowCountTitle(count),
    '$count characters left': l.remainingTextFieldCharacterCount(count),
    'rows of $count': l.pageRowsInfoTitle(1, 20, count, false),
    'rows of about $count': l.pageRowsInfoTitle(1, 20, count, true),
    if (count > 0) 'tab of $count': l.tabLabel(tabIndex: 1, tabCount: count),
  },
  for (final all24 in [false, true]) ...{
    'kind of time, $all24': l.timeOfDayFormat(alwaysUse24HourFormat: all24),
    for (var hour = 0; hour < 24; hour++)
      for (final minute in [0, 7, 59]) ...{
        '$hour:$minute, $all24': l.formatTimeOfDay(
          TimeOfDay(hour: hour, minute: minute),
          alwaysUse24HourFormat: all24,
        ),
        '$hour of $minute, $all24': l.formatHour(
          TimeOfDay(hour: hour, minute: minute),
          alwaysUse24HourFormat: all24,
        ),
        'minute $minute': l.formatMinute(TimeOfDay(hour: hour, minute: minute)),
      },
  },
  'about': l.aboutListTileTitle('Sapoche'),
  'scrim': l.scrimOnTapHint('X'),
  'from': l.dateRangeStartDateSemanticLabel('X'),
  'to': l.dateRangeEndDateSemanticLabel('X'),
};

/// [pickers]: also the iPhone's wheels for a date and a time, which the app does not have.
Map<String, Object?> cupertino(CupertinoLocalizations l, {required bool pickers}) => {
  'anteMeridiemAbbreviation': l.anteMeridiemAbbreviation,
  'postMeridiemAbbreviation': l.postMeridiemAbbreviation,
  'todayLabel': l.todayLabel,
  'alertDialogLabel': l.alertDialogLabel,
  'cutButtonLabel': l.cutButtonLabel,
  'copyButtonLabel': l.copyButtonLabel,
  'pasteButtonLabel': l.pasteButtonLabel,
  'clearButtonLabel': l.clearButtonLabel,
  'noSpellCheckReplacementsLabel': l.noSpellCheckReplacementsLabel,
  'selectAllButtonLabel': l.selectAllButtonLabel,
  'lookUpButtonLabel': l.lookUpButtonLabel,
  'searchWebButtonLabel': l.searchWebButtonLabel,
  'shareButtonLabel': l.shareButtonLabel,
  'searchTextFieldPlaceholderLabel': l.searchTextFieldPlaceholderLabel,
  'modalBarrierDismissLabel': l.modalBarrierDismissLabel,
  'menuDismissLabel': l.menuDismissLabel,
  'cancelButtonLabel': l.cancelButtonLabel,
  'backButtonLabel': l.backButtonLabel,
  'expansionTileExpandedHint': l.expansionTileExpandedHint,
  'expansionTileCollapsedHint': l.expansionTileCollapsedHint,
  'expansionTileExpandedTapHint': l.expansionTileExpandedTapHint,
  'expansionTileCollapsedTapHint': l.expansionTileCollapsedTapHint,
  'expandedHint': l.expandedHint,
  'collapsedHint': l.collapsedHint,
  if (pickers) ...wheels(l),
  'tab': l.tabSemanticsLabel(tabIndex: 2, tabCount: 5),
};

Map<String, Object?> wheels(CupertinoLocalizations l) => {
  for (var month = 1; month <= 12; month++) ...{
    'month $month': l.datePickerMonth(month),
    'month $month alone': l.datePickerStandaloneMonth(month),
    'day $month': l.datePickerDayOfMonth(month),
    for (var weekday = 1; weekday <= 7; weekday++) 'day $month on $weekday': l.datePickerDayOfMonth(month, weekday),
  },
  for (final day in days) '$day': l.datePickerMediumDate(day),
  'year': l.datePickerYear(2026),
  for (var n = 0; n < 60; n++) ...{
    if (n < 24) ...{
      'hour $n': l.datePickerHour(n),
      'hour $n spoken': l.datePickerHourSemanticsLabel(n),
      'hours $n': l.timerPickerHour(n),
      'hours $n unit': l.timerPickerHourLabel(n),
    },
    'minute $n': l.datePickerMinute(n),
    'minute $n spoken': l.datePickerMinuteSemanticsLabel(n),
    'minutes $n': l.timerPickerMinute(n),
    'minutes $n unit': l.timerPickerMinuteLabel(n),
    'seconds $n': l.timerPickerSecond(n),
    'seconds $n unit': l.timerPickerSecondLabel(n),
  },
  'order': '${l.datePickerDateOrder}, ${l.datePickerDateTimeOrder}',
  'units of hours': l.timerPickerHourLabels,
  'units of minutes': l.timerPickerMinuteLabels,
  'units of seconds': l.timerPickerSecondLabels,
};

Map<String, Object?> widgets(WidgetsLocalizations l) => {
  'textDirection': l.textDirection,
  'reorderItemToStart': l.reorderItemToStart,
  'reorderItemToEnd': l.reorderItemToEnd,
  'reorderItemUp': l.reorderItemUp,
  'reorderItemDown': l.reorderItemDown,
  'reorderItemLeft': l.reorderItemLeft,
  'reorderItemRight': l.reorderItemRight,
  'searchResultsFound': l.searchResultsFound,
  'noResultsFound': l.noResultsFound,
  'copyButtonLabel': l.copyButtonLabel,
  'cutButtonLabel': l.cutButtonLabel,
  'pasteButtonLabel': l.pasteButtonLabel,
  'selectAllButtonLabel': l.selectAllButtonLabel,
  'lookUpButtonLabel': l.lookUpButtonLabel,
  'searchWebButtonLabel': l.searchWebButtonLabel,
  'shareButtonLabel': l.shareButtonLabel,
  'radioButtonUnselectedLabel': l.radioButtonUnselectedLabel,
};

/// Flutter writes a few of its Vietnamese letters in two parts (the letter, then its mark); they look the same.
String whole(Object? text) => const {
  'o\u0300': 'ò',
  'a\u0323': 'ạ',
  'ê\u0309': 'ể',
  'ô\u0301': 'ố',
  'ơ\u0300': 'ờ',
}.entries.fold('$text', (said, letter) => said.replaceAll(letter.key, letter.value));

/// What [mine] and [theirs] say differently, name by name, so that a failure names the text and not two huge maps.
Map<String, String> differences(Map<String, Object?> mine, Map<String, Object?> theirs) => {
  for (final MapEntry(:key, :value) in theirs.entries)
    if ('${mine[key]}' != whole(value)) key: 'ours "${mine[key]}", Flutter\'s "$value"',
};

void main() {
  for (final language in ['en', 'vi']) {
    final locale = Locale(language);

    /// The texts of a kind the app uses.
    Future<T> ours<T>() async => await flutterTexts.whereType<LocalizationsDelegate<T>>().single.load(locale);

    test('$language: the texts of the material widgets are those of flutter_localizations', () async {
      final theirs = material(await GlobalMaterialLocalizations.delegate.load(locale));
      expect(differences(material(await ours<MaterialLocalizations>()), theirs), isEmpty);
    });

    test('$language: the texts of the iPhone-like widgets are those of flutter_localizations', () async {
      final pickers = language == 'vi';
      final theirs = cupertino(await GlobalCupertinoLocalizations.delegate.load(locale), pickers: pickers);
      expect(differences(cupertino(await ours<CupertinoLocalizations>(), pickers: pickers), theirs), isEmpty);
    });

    test('$language: the texts of all widgets are those of flutter_localizations', () async {
      final theirs = widgets(await GlobalWidgetsLocalizations.delegate.load(locale));
      expect(differences(widgets(await ours<WidgetsLocalizations>()), theirs), isEmpty);
    });
  }
}
