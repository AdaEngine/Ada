# Cross-platform integration requirements checklist

- [x] Does the contract cover render retirement before native handle destruction and stale callbacks after recreation? [spec.md, FR-004 and Edge Cases](../spec.md)
- [x] Does it state how async updates and coalesced redraw interact across multiple windows? [spec.md, FR-003 and SC-002](../spec.md)
- [x] Does it require effective checks of Windows Studio chrome, file drop and mixed DPI? [spec.md, User Story 1](../spec.md)
- [x] Is the Linux compositor capability boundary and explicit backend failure behavior specified? [spec.md, AdaEngine Design](../spec.md)
- [x] Are Android activity and Web host installation and lifecycle scenarios required? [spec.md, FR-005 and User Story 3](../spec.md)
- [x] Are existing Apple, embedding and headless use cases covered? [spec.md, FR-006 and Assumptions](../spec.md)
