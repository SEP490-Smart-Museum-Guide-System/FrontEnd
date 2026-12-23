import './components/common/business.css';
import './components/common/refined.css';
import './components/layout/admin.css';
import QuestionBank from './components/curation/QuestionBank';
import TopicManager from './components/artifacts/TopicManager';
import BadgeManager from './components/analytics/BadgeManager';
import CommerceManager from './components/transactions/CommerceManager';
import React, { useState } from 'react';
import { useApp } from './context/AppContext';
import Header from './components/layout/Header';
import Sidebar from './components/layout/Sidebar';
import RoleDashboard from './components/analytics/RoleDashboard';
import ArtifactList from './components/artifacts/ArtifactList';
import AIContentStudio from './components/ai_studio/AIContentStudio';
import CurationCenter from './components/curation/CurationCenter';
import SubmissionStatus from './components/curation/SubmissionStatus';
import MuseumManager from './components/museums/MuseumManager';
import MuseumStructureTree from './components/museums/MuseumStructureTree';

import TourManager from './components/tours/TourManager';
import ReviewManager from './components/reviews/ReviewManager';
import UserManager from './components/users/UserManager';
import AuditEventTable from './components/logs/AuditEventTable';
import SystemOperations from './components/operations/SystemOperations';
import ToastContainer from './components/common/ToastContainer';
import LoginScreen from './components/auth/LoginScreen';
import IndoorMapManager from './components/indoor_maps/IndoorMapManager';

export default function App() {
  const { activeTab, setActiveTab, isAuthenticated, currentMuseum, currentRole, dataErrors, loading, reload } = useApp();
  const [selectedStudioArtifact, setSelectedStudioArtifact] = useState(null);
  const [selectedStudioMode, setSelectedStudioMode] = useState('narration');
  const [questionDrafts, setQuestionDrafts] = useState(null);

  const handleOpenAIStudio = (artifact, mode = 'narration') => {
    setSelectedStudioArtifact(artifact);
    setSelectedStudioMode(mode);
    setActiveTab('ai_studio');
  };

  const renderContent = () => {
    const sources = { overview: Object.keys(loading), artifacts: ['artifacts'], curation_artifacts: ['artifacts'], ai_studio: ['museums', 'artifacts'], museums: ['museums'], spaces: ['museums'], users: [], transactions: [], tours: ['tours'], reviews: ['reviews'], review_moderation: ['reviews'], support: ['systemCases'], curation_queue: ['curationQueue'], submission_status: ['curationQueue'] }[activeTab] || [];
    if (sources.some(key => loading[key])) return <p role="status">Đang tải dữ liệu…</p>;
    if (sources.some(key => dataErrors[key])) return <p role="alert">Chưa tải được dữ liệu cho màn hình này. Hãy thử lại bằng nút phía trên.</p>;
    if (activeTab === 'transactions' && currentRole === 'systemStaff') {
      return <SystemOperations mode="reconciliation" />;
    }
    if (!currentMuseum && ['artifacts', 'curation_artifacts', 'ai_studio', 'curation_queue', 'submission_status', 'tours', 'reviews', 'spaces', 'topics', 'question_bank'].includes(activeTab)) {
      return <p role="status">{loading.museums ? 'Đang tải bảo tàng…' : 'Chưa có bảo tàng để hiển thị. Hãy tải lại hoặc kiểm tra phân công tài khoản.'}</p>;
    }
    switch (activeTab) {
      case 'overview':
        return <RoleDashboard onNavigate={setActiveTab} />;
      case 'indoor_maps':
        return <IndoorMapManager />;
      case 'museums':
        return currentRole === 'administrator'
          ? <MuseumManager />
          : <RoleDashboard onNavigate={setActiveTab} />;
      case 'spaces':
        return <MuseumStructureTree />;
      case 'artifacts':
      case 'curation_artifacts':
        return <ArtifactList onOpenAIStudio={handleOpenAIStudio} />;
      case 'ai_studio':
        return <AIContentStudio initialArtifact={selectedStudioArtifact} initialMode={selectedStudioMode} onOpenQuestionBank={drafts => { setQuestionDrafts(drafts); setActiveTab('question_bank'); }} />;
      case 'curation_queue':
        return <CurationCenter />;
      case 'submission_status':
        return <SubmissionStatus onOpenAIStudio={handleOpenAIStudio} />;
      case 'tours':
        return <TourManager />;
      case 'reviews':
        return <ReviewManager />;
      case 'support':
        return ['systemStaff', 'administrator'].includes(currentRole)
          ? <SystemOperations mode={activeTab} />
          : <p role="alert">Chỉ nhân viên hệ thống hoặc quản trị viên được xem danh mục hỗ trợ này.</p>;
      case 'refunds':
      case 'review_moderation':
        return currentRole === 'systemStaff'
          ? <SystemOperations mode={activeTab} />
          : <p role="alert">Chỉ nhân viên hệ thống được thực hiện thao tác xử lý hoàn tiền và kiểm duyệt đánh giá.</p>;
      case 'operations':
        return ['systemStaff', 'administrator', 'museumStaff'].includes(currentRole)
          ? <SystemOperations mode={activeTab} />
          : <p role="alert">Bạn không có quyền truy cập khu vực giám sát vận hành AI.</p>;
      case 'ai_guide_logs':
        return ['curator', 'administrator', 'systemStaff', 'museumStaff'].includes(currentRole)
          ? <SystemOperations mode="guide_logs" />
          : <p role="alert">Bạn không có quyền xem nhật ký hỏi đáp AI.</p>;
      case 'topics':
        return ['administrator', 'museumStaff'].includes(currentRole) ? <TopicManager key={currentMuseum?.id} /> : null;
      case 'question_bank':
        return ['administrator', 'museumStaff', 'curator'].includes(currentRole) ? <QuestionBank key={currentMuseum?.id} imported={questionDrafts} onOpenAI={artifact => handleOpenAIStudio(artifact, 'quiz')} /> : null;
      case 'badges':
        return currentRole === 'administrator' ? <BadgeManager /> : null;
      case 'users':
        return <UserManager />;
      case 'audit':
        return currentRole === 'administrator'
          ? <AuditEventTable />
          : <p role="alert">Chỉ quản trị viên được xem nhật ký hệ thống.</p>;
      case 'transactions':
        return <CommerceManager />;
      default:
        return <RoleDashboard onNavigate={setActiveTab} />;
    }
  };

  const [searchHost, setSearchHost] = useState(null);
  const [accountHost, setAccountHost] = useState(null);
  if (!isAuthenticated) return <LoginScreen />;

  return (
    <div className="app-container" data-role={currentRole}>
      {/* Sidebar navigation */}
      <Sidebar searchHost={searchHost} setAccountHost={setAccountHost} />

      {/* Main Content Area */}
      <div className="main-content">
        <Header setSearchHost={setSearchHost} accountHost={accountHost} />
        <main className="page-body">
          {Object.values(loading).some(Boolean) && <p role="status">Đang tải dữ liệu từ máy chủ…</p>}
          {Object.values(dataErrors).some(Boolean) && <details className="business-error"><summary>Một số dữ liệu chưa tải được</summary>{[...new Set(Object.values(dataErrors).filter(Boolean))].map(error => <p key={error}>{error}</p>)}<button className="btn btn-secondary btn-sm" onClick={reload}>Tải lại dữ liệu</button></details>}
          {renderContent()}
        </main>
      </div>

      {/* Global Toast Alert Layer */}
      <ToastContainer />
      
    </div>
  );
}
