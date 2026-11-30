package httpapi

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"

	"github.com/tsantanadev/cesta/backend/internal/lists"
	"github.com/tsantanadev/cesta/backend/internal/membership"
)

// ListLists returns the Lists the signed-in User is a Member of.
func (s *Server) ListLists(ctx context.Context, _ ListListsRequestObject) (ListListsResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	mine, err := s.Lists.Mine(ctx, u.ID)
	if err != nil {
		return nil, err
	}
	sums, err := s.listSummaries(ctx, mine)
	if err != nil {
		return nil, err
	}
	return ListLists200JSONResponse{Lists: sums}, nil
}

// CreateList creates a List owned by the signed-in User, or returns it on a retry.
func (s *Server) CreateList(ctx context.Context, req CreateListRequestObject) (CreateListResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	if req.Body == nil {
		return CreateList400JSONResponse{BadRequestJSONResponse{Code: ApiErrorCodeInvalidRequest, Message: "request body is required"}}, nil
	}
	l, created, err := s.Lists.Create(ctx, u.ID, req.Body.Id, req.Body.Name)
	switch {
	case errors.Is(err, lists.ErrInvalidName):
		return CreateList400JSONResponse{BadRequestJSONResponse(invalidListName())}, nil
	case errors.Is(err, lists.ErrIDTaken):
		return CreateList409JSONResponse{ConflictJSONResponse{Code: ApiErrorCodeListIdTaken, Message: "another List has this id"}}, nil
	case errors.Is(err, lists.ErrLimitReached):
		return CreateList409JSONResponse{ConflictJSONResponse(limitExceeded(s.Lists.MaxPerUser()))}, nil
	case errors.Is(err, lists.ErrDeleted):
		return CreateList409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	sum, err := s.listSummary(ctx, l)
	switch {
	case err != nil:
		return nil, err
	case created:
		return CreateList201JSONResponse(sum), nil
	default:
		return CreateList200JSONResponse(sum), nil
	}
}

// RenameList renames a List the signed-in User owns.
func (s *Server) RenameList(ctx context.Context, req RenameListRequestObject) (RenameListResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	if req.Body == nil {
		return RenameList400JSONResponse{BadRequestJSONResponse{Code: ApiErrorCodeInvalidRequest, Message: "request body is required"}}, nil
	}
	l, err := s.Lists.Rename(ctx, u.ID, req.ListId, req.Body.Name)
	switch {
	case errors.Is(err, lists.ErrInvalidName):
		return RenameList400JSONResponse{BadRequestJSONResponse(invalidListName())}, nil
	case errors.Is(err, lists.ErrNotFound):
		return RenameList404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return RenameList403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return RenameList409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	sum, err := s.listSummary(ctx, l)
	if err != nil {
		return nil, err
	}
	return RenameList200JSONResponse(sum), nil
}

// DeleteList deletes a List the signed-in User owns.
func (s *Server) DeleteList(ctx context.Context, req DeleteListRequestObject) (DeleteListResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	d, err := s.Lists.Delete(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return DeleteList404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return DeleteList403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case err != nil:
		return nil, err
	}
	return DeleteList200JSONResponse(apiDeletedList(d)), nil
}

// RestoreList restores a deleted List the signed-in User owns.
func (s *Server) RestoreList(ctx context.Context, req RestoreListRequestObject) (RestoreListResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	l, err := s.Lists.Restore(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return RestoreList404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return RestoreList403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case errors.Is(err, lists.ErrLimitReached):
		return RestoreList409JSONResponse{ConflictJSONResponse(limitExceeded(s.Lists.MaxPerUser()))}, nil
	case err != nil:
		return nil, err
	}
	sum, err := s.listSummary(ctx, l)
	if err != nil {
		return nil, err
	}
	return RestoreList200JSONResponse(sum), nil
}

// ListDeletedLists returns the Lists the signed-in User deleted and can still restore.
func (s *Server) ListDeletedLists(ctx context.Context, _ ListDeletedListsRequestObject) (ListDeletedListsResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	deleted, err := s.Lists.RecentlyDeleted(ctx, u.ID)
	if err != nil {
		return nil, err
	}
	out := ListDeletedLists200JSONResponse{Lists: make([]DeletedList, 0, len(deleted))}
	for _, d := range deleted {
		out.Lists = append(out.Lists, apiDeletedList(d))
	}
	return out, nil
}

func invalidListName() ApiError {
	return ApiError{
		Code:    ApiErrorCodeInvalidListName,
		Message: fmt.Sprintf("List name must be 1 to %d visible characters", lists.MaxNameLength),
	}
}

func listDeleted() ApiError {
	return ApiError{Code: ApiErrorCodeListDeleted, Message: "the List is deleted; restore it first"}
}

func apiDeletedList(d lists.Deleted) DeletedList {
	return DeletedList{Id: d.ID, Name: d.Name, DeletedAt: d.DeletedAt, PurgeAt: d.PurgeAt}
}

func listNotFound() ApiError {
	return ApiError{Code: ApiErrorCodeListNotFound, Message: "no such List"}
}

func notListOwner() ApiError {
	return ApiError{Code: ApiErrorCodeNotListOwner, Message: "only the List's Owner can do this"}
}

func limitExceeded(limit int) ApiError {
	return ApiError{
		Code:    ApiErrorCodeLimitExceeded,
		Message: fmt.Sprintf("the User already owns the limit of %d Lists", limit),
		Limit:   &limit,
	}
}

// listSummary returns l as the API shows it, with its count of Items to buy and Members.
func (s *Server) listSummary(ctx context.Context, l lists.Summary) (ListSummary, error) {
	sums, err := s.listSummaries(ctx, []lists.Summary{l})
	if err != nil {
		return ListSummary{}, err
	}
	return sums[0], nil
}

// listSummaries converts ls to API ListSummary values, fetching unchecked Item
// counts and Member display names in one batch each.
func (s *Server) listSummaries(ctx context.Context, ls []lists.Summary) ([]ListSummary, error) {
	ids := make([]uuid.UUID, 0, len(ls))
	seenUsers := map[uuid.UUID]bool{}
	var userIDs []uuid.UUID
	for _, l := range ls {
		ids = append(ids, l.ID)
		for _, m := range l.Members {
			if !seenUsers[m.UserID] {
				seenUsers[m.UserID] = true
				userIDs = append(userIDs, m.UserID)
			}
		}
	}
	counts, err := s.Lists.UncheckedCounts(ctx, ids)
	if err != nil {
		return nil, err
	}
	names, err := s.Identity.DisplayNames(ctx, userIDs)
	if err != nil {
		return nil, err
	}
	out := make([]ListSummary, 0, len(ls))
	for _, l := range ls {
		out = append(out, apiListSummary(l, counts[l.ID], names))
	}
	return out, nil
}

func apiListSummary(l lists.Summary, unchecked int, names map[uuid.UUID]string) ListSummary {
	return ListSummary{
		Id:                 l.ID,
		Name:               l.Name,
		Role:               Role(l.Role),
		UncheckedItemCount: unchecked,
		MemberCount:        len(l.Members),
		Members:            apiMembers(l.Members, names),
		CreatedAt:          l.CreatedAt,
	}
}

func apiMembers(ms []membership.Member, names map[uuid.UUID]string) []MemberSummary {
	out := make([]MemberSummary, 0, len(ms))
	for _, m := range ms {
		out = append(out, MemberSummary{
			Id:          m.UserID,
			DisplayName: names[m.UserID],
			Role:        Role(m.Role),
			JoinedAt:    m.JoinedAt,
		})
	}
	return out
}
