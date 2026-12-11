import type { SchoolSettings } from '@/types/school';
import type { Database } from '@/integrations/supabase/types';
import type { School } from '@/types/school';

type SchoolSettingsRow = Database['public']['Tables']['school_settings']['Row'];
type ReportCardSchool = Pick<School, 'id' | 'name' | 'logoUrl'>;

const defaultRatingOptions = ['Excellent', 'Very Good', 'Good', 'Satisfactory', 'Fair'];

export function mapReportCardSettings(
  row: SchoolSettingsRow | null,
  currentSettings: SchoolSettings,
  selectedSchool: ReportCardSchool,
): SchoolSettings {
  const fallback = currentSettings.schoolId === selectedSchool.id
    ? currentSettings
    : {
        schoolName: selectedSchool.name,
        schoolLogo: selectedSchool.logoUrl,
        academicYear: '2024/2025',
        term: 'First Term',
        motto: '',
        email: '',
        contacts: [],
        schoolId: selectedSchool.id,
      };

  if (!row || row.school_id !== selectedSchool.id) {
    return {
      ...fallback,
      schoolName: fallback.schoolName || selectedSchool.name,
      schoolLogo: fallback.schoolLogo || selectedSchool.logoUrl,
      motto: fallback.motto || '',
      email: fallback.email || '',
      contacts: fallback.contacts?.filter(Boolean) || [],
      totalSchoolDays: fallback.totalSchoolDays ?? 64,
      interestOptions: fallback.interestOptions || defaultRatingOptions,
      conductOptions: fallback.conductOptions || defaultRatingOptions,
      schoolId: selectedSchool.id,
    };
  }

  return {
    schoolName: row.school_name || selectedSchool.name,
    schoolLogo: row.logo_url || selectedSchool.logoUrl,
    academicYear: row.academic_year || '2024/2025',
    term: row.term || 'First Term',
    motto: row.motto || '',
    email: row.email || '',
    contacts: [row.phone1, row.phone2].filter((contact): contact is string => Boolean(contact)),
    totalSchoolDays: row.total_school_days ?? 64,
    interestOptions: row.interest_options || defaultRatingOptions,
    conductOptions: row.conduct_options || defaultRatingOptions,
    nextTermBegins: row.next_term_begins || undefined,
    finalClass: row.final_class || undefined,
    schoolId: selectedSchool.id,
  };
}
