import React, { createContext, useContext, useState, useEffect, ReactNode } from 'react';
import { Student, SubjectScore, SchoolSettings, ClassLevel, ALUMNI_CLASS } from '@/types/school';
import { supabase } from '@/integrations/supabase/client';
import { User, Session } from '@supabase/supabase-js';
import { useSelectedSchool } from '@/contexts/SelectedSchoolContext';
import { normalizeClassKey } from '@/lib/utils';
import { fetchAllRows } from '@/lib/fetchAll';

interface SchoolContextType {
  students: Student[];
  scores: SubjectScore[];
  settings: SchoolSettings;
  isAdmin: boolean;
  user: User | null;
  loading: boolean;
  subscriptionExpiry: string | null;
  subscriptionDaysRemaining: number | null;
  addStudent: (student: Omit<Student, 'id'>, registrationId?: string) => Promise<Student>;
  updateStudent: (id: string, updates: Partial<Student>) => Promise<void>;
  deleteStudent: (id: string) => Promise<void>;
  addScore: (score: Omit<SubjectScore, 'id'>) => Promise<SubjectScore>;
  upsertScores: (scores: Omit<SubjectScore, 'id'>[]) => Promise<SubjectScore[]>;
  updateScore: (id: string, updates: Partial<SubjectScore>) => Promise<SubjectScore>;
  getScoresByClassAndSubject: (classLevel: string, subject: string) => SubjectScore[];
  getStudentsByClass: (classLevel: string) => Student[];
  clearSubjectData: (classLevel: string, subject: string) => Promise<void>;
  updateSettings: (updates: Partial<SchoolSettings>) => Promise<void>;
  login: (email: string, password: string, isSchoolAdmin?: boolean) => Promise<boolean>;
  logout: () => Promise<void>;
  checkSchoolAdminSession: () => boolean;
  refreshData: () => Promise<void>;
}

const defaultSettings: SchoolSettings = {
  schoolName: '',
  motto: '',
  email: '',
  academicYear: '2024/2025',
  term: 'First Term',
  contacts: [],
};

const SchoolContext = createContext<SchoolContextType | undefined>(undefined);

const mapScoreRow = (s: any): SubjectScore => ({
  id: s.id,
  studentId: s.student_id,
  classLevel: (normalizeClassKey(s.class_level) || s.class_level) as ClassLevel,
  subject: s.subject,
  test1: s.test1 === null || s.test1 === undefined ? null : Number(s.test1),
  groupWork: s.group_work === null || s.group_work === undefined ? null : Number(s.group_work),
  test2: s.test2 === null || s.test2 === undefined ? null : Number(s.test2),
  project: s.project === null || s.project === undefined ? null : Number(s.project),
  examScore: s.exam === null || s.exam === undefined ? null : Number(s.exam),
  schoolId: s.school_id,
});

const scoreIdentity = (score: Pick<SubjectScore, 'studentId' | 'classLevel' | 'subject'>) => {
  const normalizedClass = normalizeClassKey(score.classLevel) || score.classLevel;
  return `${score.studentId}|${normalizedClass}|${score.subject}`;
};

const toScorePayload = (score: Omit<SubjectScore, 'id'>, schoolId: string) => ({
  student_id: score.studentId,
  class_level: normalizeClassKey(score.classLevel) || score.classLevel,
  subject: score.subject,
  test1: score.test1,
  group_work: score.groupWork,
  test2: score.test2,
  project: score.project,
  exam: score.examScore,
  school_id: schoolId,
});

const isConflictError = (error: any) =>
  error?.code === '23505' ||
  error?.code === '42P10' ||
  String(error?.message || '').toLowerCase().includes('duplicate key') ||
  String(error?.message || '').toLowerCase().includes('unique constraint') ||
  String(error?.message || '').toLowerCase().includes('no unique or exclusion constraint');

export function SchoolProvider({ children }: { children: ReactNode }) {
  const { selectedSchool } = useSelectedSchool();
  const [students, setStudents] = useState<Student[]>([]);
  const [scores, setScores] = useState<SubjectScore[]>([]);
  const [settings, setSettings] = useState<SchoolSettings>(defaultSettings);
  const [isAdmin, setIsAdmin] = useState<boolean>(false);
  const [user, setUser] = useState<User | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  const [dataLoading, setDataLoading] = useState(true);
  const [adminLoading, setAdminLoading] = useState(true);

  // Combined loading: true until BOTH data fetch and admin role check are done
  const loading = dataLoading || adminLoading;

  // Calculate subscription days remaining
  const subscriptionExpiry = selectedSchool?.subscriptionExpiry || null;
  const subscriptionDaysRemaining = subscriptionExpiry 
    ? Math.ceil((new Date(subscriptionExpiry).getTime() - new Date().getTime()) / (1000 * 60 * 60 * 24))
    : null;

  // Fetch all data from database filtered by school_id
  const fetchData = async () => {
    if (!selectedSchool) {
      setDataLoading(false);
      return;
    }

    setDataLoading(true);

    try {
      // Fetch students filtered by school_id
      const { data: studentsData, error: studentsError } = await fetchAllRows<any>(() =>
        supabase
          .from('students')
          .select('*')
          .eq('school_id', selectedSchool.id)
          .order('name')
      );
      
      if (studentsError) throw studentsError;
      
      const activeStudents = (studentsData || [])
        // Graduated students live in the Alumni bucket and are hidden from active views
        .filter(s => s.class_level !== ALUMNI_CLASS)
        .map(s => ({
          id: s.id,
          name: s.name,
          classLevel: normalizeClassKey(s.class_level) || s.class_level,
          photo: s.photo_url || undefined,
          indexNumber: s.index_number || undefined,
          attendanceDays: (s as any).attendance_days || 0,
          schoolId: s.school_id,
        }));

      setStudents(activeStudents);

      // Fetch scores for this school's students. Include legacy rows with a missing school_id
      // so old saved marks do not stay hidden and cause duplicate-key errors on the next save.
      const studentIds = activeStudents.map(student => student.id);
      const { data: scoresData, error: scoresError } = studentIds.length > 0
        ? await fetchAllRows<any>(() =>
            supabase
              .from('scores')
              .select('*')
              .or(`school_id.eq.${selectedSchool.id},school_id.is.null`)
              .in('student_id', studentIds)
              .order('id')
          )
        : { data: [] as any[], error: null };
      
      if (scoresError) throw scoresError;
      
      setScores((scoresData || []).map(mapScoreRow));

      // Fetch settings filtered by school_id
      const { data: settingsData, error: settingsError } = await supabase
        .from('school_settings')
        .select('*')
        .eq('school_id', selectedSchool.id)
        .maybeSingle();
      
      if (settingsError) throw settingsError;
      
      if (settingsData) {
        setSettings({
          schoolName: settingsData.school_name || selectedSchool.name,
          schoolLogo: settingsData.logo_url || selectedSchool.logoUrl || undefined,
          motto: settingsData.motto || '',
          email: settingsData.email || '',
          academicYear: settingsData.academic_year || '2024/2025',
          term: settingsData.term || 'First Term',
          contacts: [settingsData.phone1 || '', settingsData.phone2 || ''].filter(Boolean),
          totalSchoolDays: (settingsData as any).total_school_days || 64,
          interestOptions: (settingsData as any).interest_options || ['Excellent', 'Very Good', 'Good', 'Satisfactory', 'Fair'],
          conductOptions: (settingsData as any).conduct_options || ['Excellent', 'Very Good', 'Good', 'Satisfactory', 'Fair'],
          nextTermBegins: (settingsData as any).next_term_begins || undefined,
          finalClass: (settingsData as any).final_class || undefined,
          schoolId: selectedSchool.id,
        });
      } else {
        // Use selected school info as defaults
        setSettings({
          ...defaultSettings,
          schoolName: selectedSchool.name,
          schoolLogo: selectedSchool.logoUrl || undefined,
          schoolId: selectedSchool.id,
        });
      }
    } catch (error) {
      console.error('Error fetching data:', error);
    } finally {
      setDataLoading(false);
    }
  };

  // Check if user is admin
  const checkAdminRole = async (userId: string) => {
    const { data, error } = await supabase
      .from('user_roles')
      .select('role')
      .eq('user_id', userId)
      .eq('role', 'admin')
      .maybeSingle();
    
    if (error) {
      console.error('Error checking admin role:', error);
      return false;
    }
    
    return !!data;
  };

  const checkSchoolAdminSession = (): boolean => {
    return false;
  };

  // Initialize auth and data
  useEffect(() => {
    setAdminLoading(true);

    // Set up auth state listener
    const { data: { subscription } } = supabase.auth.onAuthStateChange(
      (event, session) => {
        setSession(session);
        setUser(session?.user ?? null);
        
        if (session?.user) {
          setTimeout(() => {
            checkAdminRole(session.user.id).then((result) => {
              setIsAdmin(result);
              setAdminLoading(false);
            });
          }, 0);
        } else {
          // Check for school admin session when no Supabase user
          const isSchoolAdmin = checkSchoolAdminSession();
          setIsAdmin(isSchoolAdmin);
          setAdminLoading(false);
        }
      }
    );

    // Check for existing session (Supabase or school admin)
    supabase.auth.getSession().then(({ data: { session } }) => {
      setSession(session);
      setUser(session?.user ?? null);
      
      if (session?.user) {
        checkAdminRole(session.user.id).then((result) => {
          setIsAdmin(result);
          setAdminLoading(false);
        });
      } else {
        // Check for school admin session
        const isSchoolAdmin = checkSchoolAdminSession();
        setIsAdmin(isSchoolAdmin);
        setAdminLoading(false);
      }
    });

    return () => subscription.unsubscribe();
  }, [selectedSchool?.id]);

  // Fetch data when selected school changes or auth state changes
  useEffect(() => {
    if (selectedSchool) {
      fetchData();
    }
  }, [selectedSchool?.id, session?.access_token]);

  const refreshData = async () => {
    await fetchData();
  };

  const addStudent = async (student: Omit<Student, 'id'>, registrationId?: string): Promise<Student> => {
    if (!selectedSchool) throw new Error('No school selected');
    const id = registrationId || crypto.randomUUID();
    const mapStudent = (row: any): Student => ({
      id: row.id, name: row.name, classLevel: normalizeClassKey(row.class_level) || row.class_level,
      photo: row.photo_url || undefined, indexNumber: row.index_number || undefined,
      attendanceDays: row.attendance_days || 0, schoolId: row.school_id,
    });
    const readSaved = () => supabase.from('students').select('*').eq('id', id).eq('school_id', selectedSchool.id).maybeSingle();
    if (registrationId) {
      const existing = await readSaved();
      if (existing.error) throw existing.error;
      if (existing.data) {
        const saved = mapStudent(existing.data);
        setStudents(prev => [...prev.filter(s => s.id !== id), saved]);
        return saved;
      }
    }
    const result = await supabase
      .from('students')
      .insert({
        id,
        name: student.name,
        class_level: normalizeClassKey(student.classLevel) || student.classLevel,
        photo_url: student.photo || null,
        attendance_days: student.attendanceDays || 0,
        school_id: selectedSchool.id,
      })
      .select()
      .single();
    // A lost insert response is not proof that the insert failed.
    const recovered = result.error ? await readSaved() : result;
    if (!recovered.data) throw result.error || recovered.error || new Error('Could not confirm the saved student. Retry safely.');
    const saved = mapStudent(recovered.data);
    setStudents(prev => [...prev.filter(s => s.id !== id), saved]);
    return saved;
  };

  const updateStudent = async (id: string, updates: Partial<Student>) => {
    const updateData: any = {};
    if (updates.name !== undefined) updateData.name = updates.name;
    if (updates.classLevel !== undefined) updateData.class_level = normalizeClassKey(updates.classLevel) || updates.classLevel;
    if (updates.photo !== undefined) updateData.photo_url = updates.photo;
    if (updates.attendanceDays !== undefined) updateData.attendance_days = updates.attendanceDays;

    if (!selectedSchool) throw new Error('No school selected');

    const { data, error } = await supabase
      .from('students')
      .update(updateData)
      .eq('id', id)
      .eq('school_id', selectedSchool.id)
      .select('*')
      .single();

    if (error) {
      console.error('Error updating student:', error);
      throw error;
    }

    if (!data) throw new Error('The student update could not be confirmed.');
    setStudents(prev => prev.map(s => s.id === id ? { ...s,
      name: data.name, classLevel: normalizeClassKey(data.class_level) || data.class_level,
      photo: data.photo_url || undefined, attendanceDays: data.attendance_days || 0,
    } : s));
  };

  const deleteStudent = async (id: string) => {
    if (!selectedSchool) throw new Error('No school selected');

    const { error } = await supabase
      .from('students')
      .delete()
      .eq('id', id)
      .eq('school_id', selectedSchool.id);

    if (error) {
      console.error('Error deleting student:', error);
      throw error;
    }

    setStudents(prev => prev.filter(s => s.id !== id));
    setScores(prev => prev.filter(s => s.studentId !== id));
  };

  const upsertScores = async (scoresToSave: Omit<SubjectScore, 'id'>[]): Promise<SubjectScore[]> => {
    if (!selectedSchool) throw new Error('No school selected');
    if (scoresToSave.length === 0) return [];

    const payload = scoresToSave.map(score => toScorePayload(score, selectedSchool.id));

    const saveIndividually = async (): Promise<SubjectScore[]> => {
      const saved: SubjectScore[] = [];

      for (const score of scoresToSave) {
        const scorePayload = toScorePayload(score, selectedSchool.id);
        const { data: existingScores, error: selectError } = await supabase
          .from('scores')
          .select('*')
          .eq('student_id', score.studentId)
          .eq('class_level', normalizeClassKey(score.classLevel) || score.classLevel)
          .eq('subject', score.subject);

        if (selectError) throw selectError;
        const existing = (existingScores || []).find((row: any) => row.school_id === selectedSchool.id) || existingScores?.[0];

        if (existing) {
          const { data: updated, error: updateError } = await supabase
            .from('scores')
            .update(scorePayload as any)
            .eq('id', existing.id)
            .select()
            .single();

          if (updateError) throw updateError;
          saved.push(mapScoreRow(updated));
          continue;
        }

        const { data: inserted, error: insertError } = await supabase
          .from('scores')
          .insert(scorePayload as any)
          .select()
          .single();

        if (!insertError) {
          saved.push(mapScoreRow(inserted));
          continue;
        }

        if (!isConflictError(insertError)) throw insertError;

        const { data: duplicateScores, error: duplicateSelectError } = await supabase
          .from('scores')
          .select('*')
          .eq('student_id', score.studentId)
          .eq('class_level', normalizeClassKey(score.classLevel) || score.classLevel)
          .eq('subject', score.subject);

        if (duplicateSelectError) throw duplicateSelectError;
        const duplicate = (duplicateScores || []).find((row: any) => row.school_id === selectedSchool.id) || duplicateScores?.[0];
        if (!duplicate) throw insertError;

        const { data: updatedDuplicate, error: duplicateUpdateError } = await supabase
          .from('scores')
          .update(scorePayload as any)
          .eq('id', duplicate.id)
          .select()
          .single();

        if (duplicateUpdateError) throw duplicateUpdateError;
        saved.push(mapScoreRow(updatedDuplicate));
      }

      return saved;
    };

    try {
      const { data, error } = await supabase
        .from('scores')
        .upsert(payload as any, {
          onConflict: 'student_id,class_level,subject',
        })
        .select();

      if (error) {
        if (isConflictError(error)) {
          const savedScores = await saveIndividually();
          const savedKeys = new Set(savedScores.map(scoreIdentity));

          setScores(prev => [
            ...prev.filter(score => !savedKeys.has(scoreIdentity(score))),
            ...savedScores,
          ]);

          return savedScores;
        }

        console.error('Error saving scores:', error);
        throw error;
      }

      const savedScores = (data || []).map(mapScoreRow);
      if (savedScores.length !== scoresToSave.length) {
        throw new Error('Scores were saved, but the latest records could not be loaded. Please refresh and try again.');
      }

      const savedKeys = new Set(savedScores.map(scoreIdentity));

      setScores(prev => [
        ...prev.filter(score => !savedKeys.has(scoreIdentity(score))),
        ...savedScores,
      ]);

      return savedScores;
    } catch (error) {
      console.error('Error saving scores:', error);
      throw error;
    }
  };

  const addScore = async (score: Omit<SubjectScore, 'id'>): Promise<SubjectScore> => {
    const savedScores = await upsertScores([score]);
    return savedScores[0];
  };

  const updateScore = async (id: string, updates: Partial<SubjectScore>): Promise<SubjectScore> => {
    const { data, error } = await supabase
      .from('scores')
      .update({
        test1: updates.test1,
        group_work: updates.groupWork,
        test2: updates.test2,
        project: updates.project,
        exam: updates.examScore,
      })
      .eq('id', id)
      .eq('school_id', selectedSchool?.id || '')
      .select()
      .single();

    if (error) {
      console.error('Error updating score:', error);
      throw error;
    }

    const persistedScore = mapScoreRow(data);
    setScores(prev =>
      prev.map(s => (s.id === id ? persistedScore : s))
    );

    return persistedScore;
  };

  const getScoresByClassAndSubject = (classLevel: string, subject: string) => {
    const normalizedSearchSubject = subject.trim().toLowerCase();
    const normalizedClass = normalizeClassKey(classLevel);

    return scores.filter(s => {
      const normalizedScoreClass = normalizeClassKey(s.classLevel);
      return normalizedScoreClass === normalizedClass &&
        (s.subject === subject || s.subject.toLowerCase() === normalizedSearchSubject);
    });
  };

  const getStudentsByClass = (classLevel: string) => {
    const normalizedClass = normalizeClassKey(classLevel);
    return students.filter(s => normalizeClassKey(s.classLevel) === normalizedClass);
  };

  const clearSubjectData = async (classLevel: string, subject: string) => {
    if (!selectedSchool) throw new Error('No school selected');

    const { error } = await supabase
      .from('scores')
      .delete()
      .eq('class_level', normalizeClassKey(classLevel) || classLevel)
      .eq('subject', subject)
      .eq('school_id', selectedSchool.id);

    if (error) {
      console.error('Error clearing subject data:', error);
      throw error;
    }

    const normalizedClass = normalizeClassKey(classLevel);

    setScores(prev =>
      prev.filter(s => !(normalizeClassKey(s.classLevel) === normalizedClass && (
        s.subject === subject || s.subject.toLowerCase() === subject.toLowerCase()
      )))
    );
  };

  const updateSettings = async (updates: Partial<SchoolSettings>) => {
    if (!selectedSchool) throw new Error('No school selected');

    const { data: existing, error: existingError } = await supabase
      .from('school_settings')
      .select('id')
      .eq('school_id', selectedSchool.id)
      .maybeSingle();

    if (existingError) throw existingError;

    const updateData: any = {
      school_name: updates.schoolName,
      logo_url: updates.schoolLogo,
      motto: updates.motto,
      email: updates.email,
      academic_year: updates.academicYear,
      term: updates.term,
      phone1: updates.contacts?.[0],
      phone2: updates.contacts?.[1],
      total_school_days: updates.totalSchoolDays,
      interest_options: updates.interestOptions,
      conduct_options: updates.conductOptions,
      next_term_begins: updates.nextTermBegins,
      final_class: updates.finalClass,
      school_id: selectedSchool.id,
    };


    if (existing) {
      const { error } = await supabase
        .from('school_settings')
        .update(updateData)
        .eq('id', existing.id)
        .eq('school_id', selectedSchool.id);

      if (error) {
        console.error('Error updating settings:', error);
        throw error;
      }
    } else {
      const { error } = await supabase
        .from('school_settings')
        .insert(updateData);

      if (error) {
        console.error('Error inserting settings:', error);
        throw error;
      }
    }

    setSettings(prev => ({ ...prev, ...updates }));
  };

  const login = async (email: string, password: string, isSchoolAdmin?: boolean): Promise<boolean> => {
    // If this is a school admin login (credentials from schools table)
    if (isSchoolAdmin) {
      setIsAdmin(true);
      setAdminLoading(false);
      if (selectedSchool) {
        await fetchData();
      }
      return true;
    }

    // Otherwise, try Supabase Auth
    const { data, error } = await supabase.auth.signInWithPassword({
      email,
      password,
    });

    if (error) {
      console.error('Login error:', error);
      return false;
    }

    if (data.user) {
      // Keep local state in sync immediately (auth listener will also update).
      setSession(data.session ?? null);
      setUser(data.user);

      const hasAdminRole = await checkAdminRole(data.user.id);
      setIsAdmin(hasAdminRole);

      // Refresh data after login using an authenticated session.
      if (hasAdminRole && selectedSchool) {
        await supabase.auth.getSession();
        await fetchData();
      }

      return hasAdminRole;
    }

    return false;
  };

  const logout = async () => {
    await supabase.auth.signOut();
    setIsAdmin(false);
    setUser(null);
    setSession(null);
  };

  return (
    <SchoolContext.Provider
      value={{
        students,
        scores,
        settings,
        isAdmin,
        user,
        loading,
        subscriptionExpiry,
        subscriptionDaysRemaining,
        addStudent,
        updateStudent,
        deleteStudent,
        addScore,
        upsertScores,
        updateScore,
        getScoresByClassAndSubject,
        getStudentsByClass,
        clearSubjectData,
        updateSettings,
        login,
        logout,
        refreshData,
        checkSchoolAdminSession,
      }}
    >
      {children}
    </SchoolContext.Provider>
  );
}

export function useSchool() {
  const context = useContext(SchoolContext);
  if (context === undefined) {
    throw new Error('useSchool must be used within a SchoolProvider');
  }
  return context;
}