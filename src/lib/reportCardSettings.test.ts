import { describe, expect, test } from 'bun:test';
import type { Database } from '@/integrations/supabase/types';
import type { School, SchoolSettings } from '@/types/school';
import { mapReportCardSettings } from './reportCardSettings';

type SchoolSettingsRow = Database['public']['Tables']['school_settings']['Row'];

const school: Pick<School, 'id' | 'name' | 'logoUrl'> = {
  id: 'school-a',
  name: 'Selected School',
  logoUrl: 'school-logo.png',
};

const cachedSettings: SchoolSettings = {
  schoolName: 'Stale School Name',
  schoolLogo: 'stale-logo.png',
  academicYear: '2024/2025',
  term: 'First Term',
  motto: 'Stale motto',
  email: 'old@example.com',
  contacts: ['111', '222'],
  schoolId: school.id,
};

const savedRow: SchoolSettingsRow = {
  id: 'settings-a',
  school_id: school.id,
  school_name: 'Saved School Name',
  logo_url: 'saved-logo.png',
  academic_year: '2026/2027',
  term: 'Second Term',
  motto: 'Learning for life',
  email: 'office@example.com',
  phone1: '123',
  phone2: null,
  total_school_days: null,
  interest_options: null,
  conduct_options: null,
  next_term_begins: null,
  final_class: null,
  created_at: '',
  updated_at: '',
};

describe('mapReportCardSettings', () => {
  test('uses the saved settings row for the selected school instead of stale context values', () => {
    expect(mapReportCardSettings(savedRow, cachedSettings, school)).toMatchObject({
      schoolName: 'Saved School Name',
      schoolLogo: 'saved-logo.png',
      academicYear: '2026/2027',
      term: 'Second Term',
      motto: 'Learning for life',
      email: 'office@example.com',
      contacts: ['123'],
      schoolId: school.id,
    });
  });

  test('ignores a settings row for another school and safely defaults absent optional values', () => {
    const wrongSchoolRow = { ...savedRow, school_id: 'school-b' };
    const settings = mapReportCardSettings(wrongSchoolRow, { ...cachedSettings, schoolId: 'school-b' }, school);

    expect(settings.schoolName).toBe(school.name);
    expect(settings.schoolLogo).toBe(school.logoUrl);
    expect(settings.motto).toBe('');
    expect(settings.email).toBe('');
    expect(settings.contacts).toEqual([]);
    expect(settings.totalSchoolDays).toBe(64);
    expect(settings.nextTermBegins).toBeUndefined();
    expect(settings.schoolId).toBe(school.id);
  });

  test('uses safe defaults when the selected school has no saved settings row', () => {
    const settings = mapReportCardSettings(null, cachedSettings, school);

    expect(settings.schoolName).toBe(cachedSettings.schoolName);
    expect(settings.motto).toBe(cachedSettings.motto);
    expect(settings.contacts).toEqual(cachedSettings.contacts);
    expect(settings.totalSchoolDays).toBe(64);
  });
});
