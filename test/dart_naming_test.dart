import 'package:openapi_enum_patch/openapi_enum_patch.dart';
import 'package:test/test.dart';

void main() {
  group('toClassName', () {
    test('joins dotted schema keys', () {
      expect(
        DartNaming.toClassName('CRM.Enums.AccountStatus'),
        'CrmEnumsAccountStatus',
      );
    });

    test('keeps acronyms the way swagger_parser 2 does', () {
      expect(
        DartNaming.toClassName('AIAnalyst.Enums.AnalysisModeType'),
        'AIAnalystEnumsAnalysisModeType',
      );
      expect(
        DartNaming.toClassName('CRM.Enums.AccountStatus'),
        'CrmEnumsAccountStatus',
      );
    });

    test('handles generic and bracketed keys', () {
      expect(DartNaming.toClassName('List[Order]'), 'ListOrder');
    });

    test('handles a bare name', () {
      expect(DartNaming.toClassName('AccountData'), 'AccountData');
    });
  });

  group('toFileStem', () {
    test('converts a class name to snake_case', () {
      expect(
        DartNaming.toFileStem('CrmEnumsAccountStatus'),
        'crm_enums_account_status',
      );
      expect(
        DartNaming.toFileStem('SocialServiceInvestorStatus'),
        'social_service_investor_status',
      );
    });

    test('keeps digits attached to their word', () {
      expect(DartNaming.toFileStem('AnalysisM20'), 'analysis_m20');
    });
  });

  group('safeMemberName', () {
    test('camel-cases the way the generator does', () {
      expect(DartNaming.safeMemberName('IN_PROGRESS'), 'inProgress');
      expect(DartNaming.safeMemberName('not-started'), 'notStarted');
      expect(DartNaming.safeMemberName('  Active  '), 'active');
    });

    test('suffixes reserved names and the enum name', () {
      expect(DartNaming.safeMemberName('class'), 'class2');
      expect(DartNaming.safeMemberName('values'), 'values2');
      expect(DartNaming.safeMemberName('Kind', enumName: 'kind'), 'kind2');
    });

    test('prefixes a leading digit or an empty name with field', () {
      expect(DartNaming.safeMemberName('2fa'), 'field2fa');
      expect(DartNaming.safeMemberName(''), 'field');
    });
  });
}
