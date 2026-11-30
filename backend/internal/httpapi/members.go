package httpapi

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"github.com/tsantanadev/cesta/backend/internal/lists"
	"github.com/tsantanadev/cesta/backend/internal/membership"
)

// ListMembers returns the active Members of a List.
func (s *Server) ListMembers(ctx context.Context, req ListMembersRequestObject) (ListMembersResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	ms, err := s.Lists.Members(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return ListMembers404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return ListMembers409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	userIDs := make([]uuid.UUID, 0, len(ms))
	for _, m := range ms {
		userIDs = append(userIDs, m.UserID)
	}
	names, err := s.Identity.DisplayNames(ctx, userIDs)
	if err != nil {
		return nil, err
	}
	return ListMembers200JSONResponse{
		Members:    apiMembers(ms, names),
		MaxMembers: s.Lists.MaxMembersPerList(),
	}, nil
}

// RemoveMember removes an Editor from a List (Owner only).
func (s *Server) RemoveMember(ctx context.Context, req RemoveMemberRequestObject) (RemoveMemberResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	err = s.Lists.RemoveMember(ctx, u.ID, req.ListId, req.UserId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return RemoveMember404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return RemoveMember403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return RemoveMember409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case errors.Is(err, membership.ErrCannotRemoveOwner):
		return RemoveMember409JSONResponse{ConflictJSONResponse{
			Code:    ApiErrorCodeCannotRemoveOwner,
			Message: "the List's Owner cannot be removed",
		}}, nil
	case errors.Is(err, membership.ErrMemberNotFound):
		return RemoveMember404JSONResponse{NotFoundJSONResponse{
			Code:    ApiErrorCodeMemberNotFound,
			Message: "no such Member on this List",
		}}, nil
	case err != nil:
		return nil, err
	}
	return RemoveMember204Response{}, nil
}

// LeaveList removes the signed-in Editor from a List.
func (s *Server) LeaveList(ctx context.Context, req LeaveListRequestObject) (LeaveListResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	err = s.Lists.Leave(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return LeaveList404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return LeaveList409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case errors.Is(err, membership.ErrOwnerCannotLeave):
		return LeaveList409JSONResponse{ConflictJSONResponse{
			Code:    ApiErrorCodeOwnerCannotLeave,
			Message: "the List's Owner cannot leave; delete the List instead",
		}}, nil
	case err != nil:
		return nil, err
	}
	return LeaveList204Response{}, nil
}
